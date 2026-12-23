import AgentDockShared
import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = RequestStore()
    private lazy var server = Server(store: store)
    private lazy var panel = CardPanel(store: store)
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let pauseItem = NSMenuItem(title: "Pause", action: #selector(togglePause), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Start at Login", action: #selector(toggleLogin), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            return NSApp.terminate(nil)
        }
        _ = panel
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(NSMenuItem(title: "Suhail Akhtar's AgentDock", action: nil, keyEquivalent: ""))
        menu.addItem(.separator())
        for item in [pauseItem, loginItem] { item.target = self; menu.addItem(item) }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit AgentDock", action: #selector(NSApplication.terminate), keyEquivalent: "q"))
        statusItem.menu = menu
        updateIcon()

        guard server.start() else {
            let alert = NSAlert()
            alert.messageText = "AgentDock could not open its socket."
            alert.informativeText = "Claude Code will use its normal prompts. Path: \(Wire.socketPath)"
            alert.runModal()
            return NSApp.terminate(nil)
        }
        installHook()
        // Start at login is on by default. Later, the menu item decides. An app on the disk image must not register.
        if Bundle.main.bundlePath.contains("/Applications/"), !UserDefaults.standard.bool(forKey: "loginConfigured") {
            do {
                try SMAppService.mainApp.register()
                UserDefaults.standard.set(true, forKey: "loginConfigured")
            } catch { NSLog("AgentDock: login item failed: \(error)") }
        }
    }

    /// Updates the copy of the hook when this version has a different one.
    private func installHook() {
        guard let source = Bundle.main.url(forAuxiliaryExecutable: "agentdock-hook"),
              let data = try? Data(contentsOf: source),
              data != FileManager.default.contents(atPath: Wire.hookPath) else { return }
        do {
            try data.write(to: URL(fileURLWithPath: Wire.hookPath), options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: Wire.hookPath)
        } catch { NSLog("AgentDock: hook copy failed: \(error)") }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        pauseItem.state = store.paused ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    private func updateIcon() {
        statusItem.button?.image = NSImage(
            systemSymbolName: store.paused ? "hand.raised.slash" : "hand.raised", accessibilityDescription: "AgentDock")
    }

    @objc private func togglePause() {
        store.paused.toggle()
        updateIcon()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSAlert(error: error).runModal() }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    // The app holds its delegate weakly.
    withExtendedLifetime(delegate) { app.run() }
}
