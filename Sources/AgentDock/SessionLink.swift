import AppKit

/// Opens the session of a card in its own app.
struct SessionLink {
    private static let claude = "com.anthropic.claudefordesktop"
    let app: String
    let session: String?
    let cwd: String
    /// The id of the iTerm session, and the terminal device for Terminal.
    let iterm: String?
    let tty: String?
    /// The pane in Rex.
    let rex: String?

    /// The hook adds these values, because only the hook runs in the session.
    init?(root: [String: Any]) {
        guard let app = root["agentdock_bundle"] as? String, !app.isEmpty else { return nil }
        self.app = app
        session = (root["session_id"] as? String).flatMap { UUID(uuidString: $0) == nil ? nil : $0 }
        cwd = root["cwd"] as? String ?? ""
        // The variable has the form "w0t1p0:<id>".
        iterm = (root["agentdock_iterm"] as? String)?.split(separator: ":").last.map(String.init)
            .flatMap { UUID(uuidString: $0) == nil ? nil : $0 }
        rex = (root["agentdock_rex"] as? String).flatMap { $0.range(of: "^block:[0-9a-f-]{36}$", options: .regularExpression) == nil ? nil : $0 }
        tty = (root["agentdock_tty"] as? String).flatMap { $0.range(of: "^/dev/ttys[0-9]+$", options: .regularExpression) == nil ? nil : $0 }
    }

    /// The icon of the app that the session runs in.
    @MainActor var icon: NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: app).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    @MainActor func open() {
        // Only an app that runs has the session, so this never starts an app.
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: app).first else { return }
        // A Mac can have two copies of an app, and only the one that runs has the session.
        let place = running.bundleURL
        // macOS can ignore `activate()` from an app that is not in front, and AgentDock never is.
        if let place { NSWorkspace.shared.openApplication(at: place, configuration: NSWorkspace.OpenConfiguration()) }
        switch app {
        case Self.claude:
            guard let session, let place else { return }
            Task.detached {
                guard let url = Self.claudeURL(session: session) else { return }
                await Self.open(url, in: place)
            }
        case "com.googlecode.iterm2":
            if let iterm, let place, let url = URL(string: "iterm2:///reveal?sessionid=\(iterm)") { Self.open(url, in: place) }
        case "com.apple.Terminal":
            if let tty { Self.selectTerminalTab(tty) }
        case "com.superlogical.rex":
            if let rex { Task.detached { Self.showRexPane(rex) } }
        case "com.microsoft.VSCode":
            var parts = URLComponents()
            parts.scheme = "vscode"
            parts.host = "file"
            parts.path = cwd
            if cwd.hasPrefix("/"), let place, let url = parts.url { Self.open(url, in: place) }
        default: break
        }
    }

    @MainActor private static func open(_ url: URL, in app: URL) {
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { NSLog("AgentDock: session link failed: \(error)") }
        }
    }

    /// The Claude app has its own id for each session, and its session files hold both ids.
    /// The files and the link are not documented. If they change, the click only brings the app to the front.
    static func claudeURL(session: String, folder: String = NSHomeDirectory() + "/Library/Application Support/Claude/claude-code-sessions") -> URL? {
        guard let files = FileManager.default.enumerator(
            at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil) else { return nil }
        for case let file as URL in files where file.pathExtension == "json" && file.lastPathComponent.hasPrefix("local_") {
            guard let data = try? Data(contentsOf: file), data.range(of: Data(session.utf8)) != nil,
                  let entry = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let id = entry["sessionId"] as? String,
                  id.range(of: "^local_[A-Za-z0-9-]{1,64}$", options: .regularExpression) != nil,
                  entry["cliSessionId"] as? String == session
                    || (entry["previousCliSessionIds"] as? [String])?.contains(session) == true else { continue }
            return URL(string: "claude://code/continue?session=\(id)")
        }
        return nil
    }

    /// macOS asks the user one time if AgentDock can control Terminal.
    private static func selectTerminalTab(_ tty: String) {
        let script = """
        tell application "Terminal"
            activate
            repeat with w in windows
                repeat with t in tabs of w
                    if tty of t is "\(tty)" then
                        set selected of t to true
                        set index of w to 1
                        return
                    end if
                end repeat
            end repeat
        end tell
        """
        Task.detached { run("/usr/bin/osascript", ["-e", script]) }
    }

    /// The tool of Rex selects the pane and its tab. Then the app shows the session, and macOS asks the user one time
    /// if AgentDock can control Rex.
    private static func showRexPane(_ block: String) {
        let tool = NSHomeDirectory() + "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
        let options = ["--autostart=false", "--timeout", "3s"]
        run(tool, options + ["focus", "-s", block, block])
        // The user can move a tab to another session, so this asks for the session at the time of the click.
        guard let data = run(tool, options + ["session", "inspect", block, "--json"]), let session = rexSession(data) else { return }
        run("/usr/bin/osascript", ["-e", """
        tell application id "com.superlogical.rex"
            show (first session whose id ends with "/\(session)")
            activate
        end tell
        """])
    }

    static func rexSession(_ json: Data) -> String? {
        let session = (try? JSONSerialization.jsonObject(with: json) as? [String: Any])?["session_id"] as? String
        return session.flatMap { $0.range(of: "^session:[0-9a-f-]{36}$", options: .regularExpression) == nil ? nil : $0 }
    }

    /// Waits for the program, so do not call this on the main thread.
    @discardableResult
    private static func run(_ path: String, _ arguments: [String]) -> Data? {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = output
        do { try process.run() } catch {
            NSLog("AgentDock: \(path) did not start: \(error)")
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            NSLog("AgentDock: \(path) failed with \(process.terminationStatus)")
            return nil
        }
        return data
    }
}
