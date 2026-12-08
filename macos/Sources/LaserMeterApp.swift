import AppKit
import SwiftUI

@main
struct LaserMeterApp: App {
    @NSApplicationDelegateAdaptor(WindowManager.self) private var windows
    @StateObject private var session = MeterSession(catalog: ProfileCatalog())

    var body: some Scene {
        MenuBarExtra {
            Text(session.status)
            if let reading = session.latestReading { Text("Last reading: \(reading)") }
            if let message = session.outputMessage { Text(message) }
            if let message = session.outputMessage ?? session.availability ?? session.problem {
                Button("Copy Message") {
                    let clipboard = NSPasteboard.general
                    clipboard.clearContents()
                    clipboard.setString(message, forType: .string)
                }
            }
            Divider()
            Button("Find Meter…") { showFinder() }.keyboardShortcut("f")
            Button("Reconnect") { if let meter = session.lastMeter { session.connect(meter) } }
                .disabled(session.lastMeter == nil || session.availability != nil || session.phase == .connecting || session.phase == .disconnecting)
            Button("Disconnect") { session.disconnect() }.disabled(session.phase != .ready && session.phase != .connecting)
            Button("Device Profiles…") {
                windows.show("Device Profiles", size: NSSize(width: 830, height: 410)) {
                    ProfilesView(catalog: session.catalog)
                }
            }
            Divider()
            Picker("Output Format", selection: $session.unit) {
                Text("Whole millimetres").tag(OutputUnit.mm)
                Text("Metres (3 decimal places)").tag(OutputUnit.m)
            }.pickerStyle(.menu)
            Toggle("Enable Keyboard Output", isOn: $session.keyboardEnabled)
            if session.keyboardEnabled && session.needsAccessibility {
                Text("In Accessibility, allow Laser Meter Keyboard to control this computer.")
                Button("Show This App in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }
            }
            Button("Open Accessibility Settings…") { session.openAccessibilitySettings() }
            if session.keyboardEnabled && session.requestedKeyboardAccess {
                Text("Already enabled access? If typing still fails, reopen the app.")
                Button("Quit and Reopen App…") { windows.confirmRelaunch(session: session) }
            }
            Button("Scan Duration…") {
                windows.show("Scan Duration", size: NSSize(width: 300, height: 105), resizable: false) {
                    ScanDurationView(session: session, close: { windows.close("Scan Duration") },
                                     seconds: String(session.scanSeconds))
                }
            }
            Button("Restart Bluetooth Session") { showFinder(restart: true) }
            Divider()
            Button("About Laser Meter Keyboard") {
                windows.show("About Laser Meter Keyboard", size: NSSize(width: 400, height: 300), resizable: false) {
                    AboutView()
                }
            }
            Button("Quit Laser Meter Keyboard") { session.shutdown(); NSApp.terminate(nil) }.keyboardShortcut("q")
        } label: {
            Image(nsImage: Self.meterIcon(badge: session.statusBadge))
                .accessibilityLabel("Laser Meter Keyboard, \(session.status)")
        }
        .menuBarExtraStyle(.menu)
    }

    private static func meterIcon(badge: String?) -> NSImage {
        let size = NSSize(width: badge == nil ? 18 : 26, height: 18)
        let icon = NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.translateBy(x: 5, y: 1.5)
            context.rotate(by: -.pi / 5)
            context.setFillColor(NSColor.black.cgColor)
            context.addPath(CGPath(roundedRect: CGRect(x: -3.5, y: 0, width: 7, height: 13),
                                   cornerWidth: 1.7, cornerHeight: 1.7, transform: nil))
            context.fillPath()
            context.fill(CGRect(x: -0.75, y: 13.8, width: 1.5, height: 4.5))
            context.setBlendMode(.clear)
            context.fill(CGRect(x: -2, y: 6.8, width: 4, height: 4.3))
            context.fillEllipse(in: CGRect(x: -1, y: 2.7, width: 2, height: 2))
            context.restoreGState()
            if let badge, let symbol = NSImage(systemSymbolName: badge, accessibilityDescription: nil) {
                symbol.draw(in: NSRect(x: 15, y: 0, width: 11, height: 11))
            }
            return true
        }
        icon.isTemplate = true
        return icon
    }

    private func showFinder(restart: Bool = false) {
        windows.show("Find Meter", size: NSSize(width: 810, height: 400), onClose: { session.stopScan() }) {
            FinderView(session: session, catalog: session.catalog, close: { windows.close("Find Meter") })
        }
        session.scan(restart: restart) { windows.focus("Find Meter") }
    }
}

private struct AboutView: View {
    private static let logo = Bundle.main.url(forResource: "BGDLogo", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        VStack(spacing: 0) {
            if let logo = Self.logo {
                Image(nsImage: logo)
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 252)
                    .frame(maxWidth: .infinity)
                    .frame(height: 100)
                    .background(Color.white)
                    .accessibilityLabel("Bruce Goldsmith Design")
            }
            Divider()
            VStack(spacing: 10) {
                Text("Laser Meter Keyboard").font(.title2.bold())
                Text("Created and maintained by Bruce Goldsmith Design.")
                VStack(spacing: 4) {
                    Text("Developers")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    Text("Kayvan Arianpour")
                    Text("Gunnar Goldsmith")
                }
                Link("www.flybgd.com", destination: URL(string: "https://www.flybgd.com/")!)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

final class WindowManager: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var windows: [String: NSWindow] = [:]
    private var closingActions: [String: () -> Void] = [:]
    private var previousApp: NSRunningApplication?
    private var relaunching = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @MainActor
    func confirmRelaunch(session: MeterSession) {
        guard !relaunching else { return }
        let alert = NSAlert()
        alert.messageText = "Reopen Laser Meter Keyboard?"
        alert.informativeText = "After the app reopens, choose Find Meter… to reconnect your meter."
        alert.addButton(withTitle: "Quit and Reopen")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        relaunching = true
        Task { @MainActor in
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            configuration.activates = false
            do {
                _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
                session.shutdown()
                NSApp.terminate(nil)
            } catch {
                relaunching = false
                let failure = NSAlert(error: error)
                failure.messageText = "Could not reopen Laser Meter Keyboard."
                failure.runModal()
            }
        }
    }

    func show<Content: View>(_ title: String, size: NSSize, resizable: Bool = true,
                             onClose: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        let front = NSWorkspace.shared.frontmostApplication
        if let front, front != .current { previousApp = front }
        if windows[title] == nil {
            var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
            if resizable { style.insert(.resizable) }
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: style,
                                  backing: .buffered, defer: false)
            window.title = title
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: content())
            window.setContentSize(size)
            window.center()
            windows[title] = window
            closingActions[title] = onClose
        }
        focus(title)
    }

    func focus(_ title: String) {
        guard let window = windows[title] else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close(_ title: String) { windows[title]?.close() }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        closingActions.removeValue(forKey: window.title)?()
        windows.removeValue(forKey: window.title)
        if windows.isEmpty {
            if NSApp.isActive {
                NSApp.hide(nil)
                previousApp?.activate(options: [])
            }
            previousApp = nil
        }
    }
}
