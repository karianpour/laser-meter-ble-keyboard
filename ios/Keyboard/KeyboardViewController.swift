import UIKit

final class KeyboardViewController: UIInputViewController {
    private let readingLabel = UILabel()
    private let autoSwitch = UISwitch()
    private let insertButton = UIButton(type: .system)
    private let globe = UIButton(type: .system)
    private var cursor = ReadingCursor()
    private var latest: MeterReading?
    private var timer: Timer?
    private var isVisible = false
    private var hostActive = true
    private var document: UUID?
    private var store: ReadingStore?

    override func viewDidLoad() {
        super.viewDidLoad()
        UserDefaults.standard.register(defaults: ["autoInsert": true])
        autoSwitch.isOn = UserDefaults.standard.bool(forKey: "autoInsert")
        autoSwitch.accessibilityLabel = "Auto-insert new measurements"
        autoSwitch.addTarget(self, action: #selector(toggleAutomatic), for: .valueChanged)
        readingLabel.adjustsFontSizeToFitWidth = true
        readingLabel.minimumScaleFactor = 0.65
        readingLabel.font = .monospacedDigitSystemFont(ofSize: 18, weight: .semibold)
        readingLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let autoLabel = UILabel()
        autoLabel.text = "Auto-insert"
        autoLabel.font = .preferredFont(forTextStyle: .subheadline)
        autoLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        let top = UIStackView(arrangedSubviews: [readingLabel, autoLabel, autoSwitch])
        top.spacing = 8
        top.alignment = .center

        insertButton.setTitle("Insert Latest", for: .normal)
        insertButton.addTarget(self, action: #selector(insertLatest), for: .touchUpInside)
        globe.setImage(UIImage(systemName: "globe"), for: .normal)
        globe.accessibilityLabel = "Next keyboard"
        globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        let controls = row([globe, insertButton, key("Space") { [weak self] in self?.textDocumentProxy.insertText(" ") },
                            key("Return") { [weak self] in self?.textDocumentProxy.insertText("\n") }])
        var keys = "1234567890.".map { digit in key(String(digit)) { [weak self] in self?.textDocumentProxy.insertText(String(digit)) } }
        let delete = key("⌫") { [weak self] in self?.textDocumentProxy.deleteBackward() }
        delete.accessibilityLabel = "Delete"
        keys.append(delete)
        let stack = UIStackView(arrangedSubviews: [top, row(Array(keys.prefix(6))), row(Array(keys.suffix(6))), controls])
        stack.axis = .vertical
        stack.spacing = 6
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = .secondarySystemBackground
        view.addSubview(stack)
        let height = view.heightAnchor.constraint(equalToConstant: 205)
        height.priority = .defaultHigh
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([height, stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 8),
                                    stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -8),
                                    stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 6),
                                    stack.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -6)])
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(hostPaused), name: .NSExtensionHostWillResignActive, object: nil)
        center.addObserver(self, selector: #selector(hostResumed), name: .NSExtensionHostDidBecomeActive, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isVisible = true
        globe.isHidden = !needsInputModeSwitchKey
        startIfVisible()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isVisible = false
        stop()
    }

    @objc private func hostPaused() { hostActive = false; stop() }
    @objc private func hostResumed() { hostActive = true; startIfVisible() }

    private func startIfVisible() {
        guard isVisible, hostActive, timer == nil else { return }
        cursor = ReadingCursor()
        document = textDocumentProxy.documentIdentifier
        refresh()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.refresh() }
        timer.tolerance = 0.05
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        guard isVisible, hostActive else { return }
        do {
            if store == nil { store = try ReadingStore.forAppGroup() }
            guard let log = try store?.read() else {
                latest = nil
                readingLabel.text = "Open Laser Meter to connect"
                insertButton.isEnabled = false
                return
            }
            if document != textDocumentProxy.documentIdentifier {
                document = textDocumentProxy.documentIdentifier
                cursor = ReadingCursor()
            }
            let pending = cursor.pending(in: log)
            latest = log.readings.last
            readingLabel.text = latest.map { "\($0.text) \($0.unit)" } ?? "Waiting for a reading"
            insertButton.isEnabled = !autoSwitch.isOn && latest != nil
            if autoSwitch.isOn { for reading in pending { insert(reading) } }
        } catch {
            cursor = ReadingCursor()
            latest = nil
            insertButton.isEnabled = false
            readingLabel.text = error.localizedDescription
        }
    }

    @objc private func toggleAutomatic() {
        cursor = ReadingCursor()
        UserDefaults.standard.set(autoSwitch.isOn, forKey: "autoInsert")
        refresh()
    }

    @objc private func insertLatest() {
        refresh()
        if !autoSwitch.isOn, let latest { insert(latest) }
    }

    private func insert(_ reading: MeterReading) {
        textDocumentProxy.insertText(reading.text)
        if reading.appendReturn { textDocumentProxy.insertText("\n") }
    }

    private func key(_ title: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system, primaryAction: UIAction(title: title) { _ in action() })
        button.backgroundColor = .systemBackground
        button.layer.cornerRadius = 6
        return button
    }

    private func row(_ buttons: [UIButton]) -> UIStackView {
        let row = UIStackView(arrangedSubviews: buttons)
        row.spacing = 5
        row.distribution = .fillEqually
        return row
    }
}
