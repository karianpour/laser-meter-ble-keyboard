import AppKit
import CoreBluetooth

struct NearbyMeter: Identifiable {
    let id: UUID
    var name: String
    var rssi: Int?
    var title: String { name.isEmpty ? "Unnamed device" : name }
}

final class MeterSession: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    enum Phase { case idle, connecting, ready, disconnecting }
    private static let keyboardPermissionMessage = "To type readings, allow this app to control this computer in Accessibility settings."

    let catalog: ProfileCatalog
    @Published private(set) var nearby: [UUID: NearbyMeter] = [:]
    @Published private(set) var phase = Phase.idle
    @Published private(set) var scanning = false
    @Published private(set) var availability: String?
    @Published private(set) var problem: String?
    @Published private(set) var lastMeter: NearbyMeter?
    @Published private(set) var latestReading: String?
    @Published private(set) var outputMessage: String?
    @Published private(set) var needsAccessibility = false
    @Published private(set) var requestedKeyboardAccess = false

    @Published var unit: OutputUnit { didSet { defaults.set(unit.rawValue, forKey: "unit") } }
    @Published var keyboardEnabled: Bool {
        didSet {
            defaults.set(keyboardEnabled, forKey: "keyboardEnabled")
            outputMessage = nil
        }
    }
    @Published var scanSeconds: Double { didSet { defaults.set(scanSeconds, forKey: "scanSeconds") } }

    private let defaults: UserDefaults
    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var active: CBPeripheral?
    private var profile: MeterProfile?
    private var characteristic: CBCharacteristic?
    private var pendingCommand: Data?
    private var nextMeter: NearbyMeter?
    private var wantsScan = false
    private var onBluetoothPermissionDecision: (() -> Void)?
    private var scanTimer: Timer?
    private var connectionTimer: Timer?

    init(catalog: ProfileCatalog, defaults: UserDefaults = .standard) {
        self.catalog = catalog
        self.defaults = defaults
        if defaults.object(forKey: "dryRun") != nil {
            if defaults.object(forKey: "keyboardEnabled") == nil {
                defaults.set(!defaults.bool(forKey: "dryRun"), forKey: "keyboardEnabled")
            }
            defaults.removeObject(forKey: "dryRun")
        }
        defaults.register(defaults: ["unit": "mm", "keyboardEnabled": true, "scanSeconds": 20.0])
        unit = OutputUnit(rawValue: defaults.string(forKey: "unit") ?? "") ?? .mm
        keyboardEnabled = defaults.bool(forKey: "keyboardEnabled")
        let seconds = defaults.double(forKey: "scanSeconds")
        scanSeconds = seconds.isFinite && seconds > 0 ? seconds : 20
        super.init()
        refreshKeyboardPermission()
        NotificationCenter.default.addObserver(self, selector: #selector(menuOpened(_:)), name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuClosed(_:)), name: NSMenu.didEndTrackingNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(applicationDeactivated(_:)),
                                                          name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
    }

    var status: String {
        if let availability { return availability }
        switch phase {
        case .idle: return scanning ? "Scanning for meters…" : (problem ?? "Disconnected")
        case .connecting: return "Connecting to \(lastMeter?.title ?? "meter")…"
        case .ready: return "Connected to \(lastMeter?.title ?? "meter")"
        case .disconnecting: return "Disconnecting…"
        }
    }

    var statusBadge: String? {
        if availability != nil || problem != nil { return "exclamationmark.triangle" }
        if phase == .ready { return "checkmark.circle.fill" }
        if scanning || phase != .idle { return "antenna.radiowaves.left.and.right" }
        return nil
    }

    func scan(restart: Bool = false, onPermissionDecision: (() -> Void)? = nil) {
        if restart { resetManager() }
        if let onPermissionDecision, CBManager.authorization == .notDetermined {
            onBluetoothPermissionDecision = onPermissionDecision
            availability = "Waiting for Bluetooth permission…"
        }
        wantsScan = true
        problem = nil
        if let central {
            if central.state == .poweredOn { beginScan(central) }
        } else {
            central = CBCentralManager(delegate: self, queue: .main)
        }
    }

    private func beginScan(_ manager: CBCentralManager) {
        stopScan()
        nearby.removeAll()
        peripherals.removeAll()
        scanning = true
        manager.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        scanTimer = timer(after: scanSeconds) { [weak self] in self?.stopScan() }
    }

    func stopScan() {
        onBluetoothPermissionDecision = nil
        wantsScan = false
        stopActiveScan()
    }

    private func stopActiveScan() {
        scanTimer?.invalidate()
        scanTimer = nil
        if central?.isScanning == true { central?.stopScan() }
        scanning = false
    }

    func shutdown() {
        resetManager()
    }

    private func resetManager() {
        stopScan()
        if let active { central?.cancelPeripheralConnection(active) }
        central?.delegate = nil
        central = nil
        clearConnection()
        nextMeter = nil
        peripherals.removeAll()
        nearby.removeAll()
        availability = nil
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === self.central else { return }
        if CBManager.authorization != .notDetermined, let present = onBluetoothPermissionDecision {
            onBluetoothPermissionDecision = nil
            present()
        }
        switch central.state {
        case .poweredOn:
            availability = nil
            if wantsScan { beginScan(central) }
            return
        case .poweredOff: availability = "Bluetooth is off. Turn it on in System Settings."
        case .unauthorized: availability = "Allow Bluetooth access in System Settings."
        case .unsupported: availability = "Bluetooth LE is unavailable on this Mac."
        case .resetting: availability = "Bluetooth is resetting…"
        default: availability = onBluetoothPermissionDecision == nil ? "Waiting for Bluetooth…" : "Waiting for Bluetooth permission…"
        }
        let resumeScan = wantsScan || scanning
        stopActiveScan()
        wantsScan = resumeScan
        nextMeter = nil
        clearConnection()
        nearby.removeAll()
        peripherals.removeAll()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard central === self.central, scanning else { return }
        let id = peripheral.identifier
        let previous = nearby[id]?.name ?? ""
        let advertised = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        var name = advertised ?? peripheral.name ?? ""
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            (catalog.profile(name: previous, identifier: id) != nil && catalog.profile(name: name, identifier: id) == nil) {
            name = previous
        }
        peripherals[id] = peripheral
        nearby[id] = NearbyMeter(id: id, name: name, rssi: RSSI.intValue == 127 ? nil : RSSI.intValue)
    }

    func connect(_ meter: NearbyMeter) {
        stopScan()
        guard let central, central.state == .poweredOn else { problem = "Scan with Bluetooth turned on first."; return }
        guard let selected = catalog.profile(name: meter.name, identifier: meter.id) else {
            problem = "Add a device profile before connecting."; return
        }
        if active != nil {
            nextMeter = meter
            cancelActive()
            return
        }
        guard let peripheral = peripherals[meter.id] ?? central.retrievePeripherals(withIdentifiers: [meter.id]).first else {
            problem = "Meter unavailable. Scan again."; return
        }
        problem = nil
        outputMessage = nil
        latestReading = nil
        lastMeter = meter
        active = peripheral
        profile = selected
        peripheral.delegate = self
        phase = .connecting
        central.connect(peripheral)
        connectionTimer = timer(after: 15) { [weak self] in self?.fail("Connection timed out. Check the meter and reconnect.") }
    }

    func disconnect() {
        nextMeter = nil
        problem = nil
        cancelActive()
    }

    private func cancelActive() {
        guard let active, phase != .disconnecting else { return }
        phase = .disconnecting
        connectionTimer?.invalidate()
        central?.cancelPeripheralConnection(active)
        connectionTimer = timer(after: 5) { [weak self] in
            guard let self else { return }
            self.resetManager()
            self.problem = "Bluetooth did not finish disconnecting. Scan again."
        }
    }

    private func fail(_ message: String) {
        problem = message
        nextMeter = nil
        cancelActive()
    }

    private func clearConnection() {
        connectionTimer?.invalidate()
        connectionTimer = nil
        active?.delegate = nil
        active = nil
        profile = nil
        characteristic = nil
        pendingCommand = nil
        phase = .idle
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === self.central, active === peripheral, phase == .connecting, let profile else { return }
        peripheral.discoverServices([CBUUID(string: profile.service)])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        ended(central, peripheral, error: error, fallback: "Could not connect to the meter.")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        ended(central, peripheral, error: error, fallback: "Meter disconnected.")
    }

    private func ended(_ manager: CBCentralManager, _ peripheral: CBPeripheral, error: Error?, fallback: String) {
        guard manager === central, active === peripheral else { return }
        if phase != .disconnecting { problem = error?.localizedDescription ?? fallback }
        clearConnection()
        if let nextMeter {
            self.nextMeter = nil
            connect(nextMeter)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard active === peripheral, phase == .connecting, let profile else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == CBUUID(string: profile.service) }) else {
            fail(error?.localizedDescription ?? "Measurement service was not found."); return
        }
        peripheral.discoverCharacteristics([CBUUID(string: profile.characteristic)], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        guard active === peripheral, let profile, phase == .ready || phase == .connecting else { return }
        if invalidatedServices.contains(where: { $0.uuid == CBUUID(string: profile.service) }) {
            fail("The meter’s measurement service changed. Reconnect to subscribe again.")
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard active === peripheral, phase == .connecting, let profile else { return }
        guard error == nil, let channel = service.characteristics?.first(where: { $0.uuid == CBUUID(string: profile.characteristic) }),
              !channel.properties.intersection([.notify, .indicate]).isEmpty else {
            fail(error?.localizedDescription ?? "Measurement notifications are unavailable."); return
        }
        characteristic = channel
        peripheral.setNotifyValue(true, for: channel)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor channel: CBCharacteristic, error: Error?) {
        guard active === peripheral, characteristic === channel, phase == .connecting || phase == .ready, let profile else { return }
        guard error == nil, channel.isNotifying else { fail(error?.localizedDescription ?? "Meter stopped sending notifications."); return }
        guard phase == .connecting else { return }
        do {
            let bytes = try profile.commandBytes()
            if bytes.isEmpty { ready(); return }
            let type: CBCharacteristicWriteType = channel.properties.contains(.write) ? .withResponse : .withoutResponse
            guard channel.properties.contains(.write) || channel.properties.contains(.writeWithoutResponse),
                  bytes.count <= peripheral.maximumWriteValueLength(for: type) else {
                fail("The measurement characteristic cannot accept this start command."); return
            }
            if type == .withResponse {
                peripheral.writeValue(bytes, for: channel, type: type)
            } else {
                pendingCommand = bytes
                peripheralIsReady(toSendWriteWithoutResponse: peripheral)
            }
        } catch { fail(error.localizedDescription) }
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        guard active === peripheral, phase == .connecting, let pendingCommand, let characteristic,
              peripheral.canSendWriteWithoutResponse else { return }
        self.pendingCommand = nil
        peripheral.writeValue(pendingCommand, for: characteristic, type: .withoutResponse)
        ready()
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor channel: CBCharacteristic, error: Error?) {
        guard active === peripheral, characteristic === channel, phase == .connecting else { return }
        if let error { fail(error.localizedDescription) } else { ready() }
    }

    private func ready() {
        connectionTimer?.invalidate()
        connectionTimer = nil
        refreshKeyboardPermission()
        phase = .ready
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor channel: CBCharacteristic, error: Error?) {
        guard active === peripheral, characteristic === channel, phase == .ready, let profile else { return }
        if let error { outputMessage = error.localizedDescription; return }
        guard let data = channel.value else { return }
        do {
            guard let metres = try profile.decoder.metres(from: data) else { return }
            let text = try unit.formatted(metres)
            latestReading = "\(text) \(unit.rawValue)"
            guard keyboardEnabled else { outputMessage = "Keyboard output is off."; return }
            guard !menuTracking else { outputMessage = "Close the meter menu before measuring."; return }
            guard let target = NSWorkspace.shared.frontmostApplication, !target.isTerminated,
                  target.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
                outputMessage = "Click a text field in another app before measuring."; return
            }
            refreshKeyboardPermission()
            guard !needsAccessibility else {
                outputMessage = Self.keyboardPermissionMessage; return
            }
            try KeyboardOutput.submit(text, to: target.processIdentifier)
            outputMessage = "Sent keystrokes to \(target.localizedName ?? "the focused app")."
            NSSound.beep()
        } catch { outputMessage = error.localizedDescription }
    }

    private var trackingMenus = Set<ObjectIdentifier>()
    private var menuTracking: Bool { !trackingMenus.isEmpty }

    @objc private func menuOpened(_ note: Notification) {
        if let menu = note.object as? NSMenu { trackingMenus.insert(ObjectIdentifier(menu)) }
        refreshKeyboardPermission()
    }

    @objc private func menuClosed(_ note: Notification) {
        if let menu = note.object as? NSMenu { trackingMenus.remove(ObjectIdentifier(menu)) }
    }

    func openAccessibilitySettings() {
        requestedKeyboardAccess = true
        if !CGPreflightPostEventAccess() { _ = CGRequestPostEventAccess() }
        refreshKeyboardPermission()
        let pane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        if !NSWorkspace.shared.open(pane) {
            let alert = NSAlert()
            alert.messageText = "Open Accessibility in System Settings"
            alert.informativeText = "Choose Privacy & Security → Accessibility and enable Laser Meter Keyboard. If it’s missing, click + and select the app."
            alert.runModal()
        }
    }

    @objc private func applicationDeactivated(_ note: Notification) {
        guard let application = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              application.bundleIdentifier == "com.apple.systempreferences" else { return }
        refreshKeyboardPermission()
    }

    private func refreshKeyboardPermission() {
        let needsAccess = !CGPreflightPostEventAccess()
        if needsAccessibility != needsAccess { needsAccessibility = needsAccess }
        if !needsAccess && outputMessage == Self.keyboardPermissionMessage { outputMessage = nil }
    }

    private func timer(after seconds: Double, _ action: @escaping () -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in action() }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}
