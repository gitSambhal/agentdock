import AgentDockShared
import Combine
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let store = RequestStore()
    private lazy var server = Server(store: store)
    private lazy var panel = CardPanel(store: store)
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private var iconUpdates: AnyCancellable?
    /// The app that was in front before the menu opened.
    private var previousApp: NSRunningApplication?
    private var outsideClicks: Any?
    private var closedAt = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            return NSApp.terminate(nil)
        }
        _ = panel
        store.onCue = { cue in
            guard let sound = NSSound(named: cue.rawValue) else { return }
            sound.stop()
            sound.volume = 0.6
            sound.play()
        }
        popover.behavior = .transient
        popover.delegate = self
        statusItem.button?.target = self
        statusItem.button?.action = #selector(toggleMenu)
        // The button is highlighted while the menu is open, as for other menus.
        statusItem.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        iconUpdates = store.$paused.combineLatest(store.$queue).sink { [weak self] paused, queue in
            self?.updateIcon(paused: paused, isWaiting: queue.contains { !$0.isFinished }, isFinished: queue.contains(where: \.isFinished))
        }

        guard server.start() else {
            let alert = NSAlert()
            alert.messageText = "AgentDock could not open its socket."
            alert.informativeText = "Claude Code will use its normal prompts. Path: \(Wire.socketPath)"
            alert.runModal()
            return NSApp.terminate(nil)
        }
        installHook()
        // Start at login is on by default. Later, the menu decides. An app on the disk image must not register.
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

    private func updateIcon(paused: Bool, isWaiting: Bool, isFinished: Bool) {
        statusItem.button?.image = NSImage(
            systemSymbolName: paused ? "hand.raised.slash" : isWaiting ? "hand.raised.fill" : isFinished ? "checkmark.circle.fill" : "hand.raised",
            accessibilityDescription: paused ? "AgentDock, paused" : isWaiting ? "AgentDock, a request waits" : isFinished ? "AgentDock, Claude finished" : "AgentDock")
    }

    @objc private func toggleMenu() {
        guard let button = statusItem.button else { return }
        if popover.isShown { return popover.performClose(nil) }
        // The same click can close the menu first. It must not open the menu again.
        guard Date().timeIntervalSince(closedAt) > 0.25 else { return }
        // A new view each time, so that it shows the current state of the login item.
        let content = NSHostingController(rootView: MenuPanel(store: store) { [weak self] in
            self?.popover.performClose(nil)
            self?.store.showSample()
        })
        // The popover needs the full size before it opens. If it grows later, its top goes off the screen.
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content
        popover.contentSize = content.view.fittingSize
        previousApp = NSWorkspace.shared.frontmostApplication
        // For the keyboard. macOS can ignore this, so the monitor closes the menu on a click in another app.
        NSApp.activate()
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.popover.performClose(nil)
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        DispatchQueue.main.async { button.highlight(true) }
    }

    func popoverDidClose(_ notification: Notification) {
        closedAt = Date()
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        statusItem.button?.highlight(false)
        popover.contentViewController = nil
        // Gives the keyboard back, unless the user already clicked in another app.
        if NSApp.isActive, let previousApp, previousApp != .current {
            NSApp.yieldActivation(to: previousApp)
            previousApp.activate()
        }
        previousApp = nil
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
