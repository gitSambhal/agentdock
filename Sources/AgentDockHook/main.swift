// Claude Code runs this for each PermissionRequest event, and for each Stop event if the user wants to see finished answers.
// On any problem it prints nothing and exits 0, so that the normal prompt stays in charge.
import AgentDockShared
import Foundation

signal(SIGPIPE, SIG_IGN)

// The user must read a plan first, so the agent session handles it.
let unsupportedTools: Set<String> = ["ExitPlanMode"]

let input = FileHandle.standardInput.readDataToEndOfFile()
guard var request = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
      let isFinished = Optional(request["hook_event_name"] as? String == "Stop")
else { exit(0) }
if !isFinished {
    guard let tool = request["tool_name"] as? String, !unsupportedTools.contains(tool) else { exit(0) }
}

// Only this process knows which app the session runs in.
let environment = ProcessInfo.processInfo.environment
if environment["CLAUDE_CODE_ENTRYPOINT"] == "claude-desktop" {
    request["agentdock_app"] = "Claude app"
} else if let terminal = environment["TERM_PROGRAM"], !terminal.isEmpty {
    let names = ["Apple_Terminal": "Terminal", "iTerm.app": "iTerm", "vscode": "VS Code", "ghostty": "Ghostty", "rex": "Rex",
                 // The terminal panel in the Claude app.
                 "claude-desktop": "Claude app"]
    request["agentdock_app"] = names[terminal] ?? terminal
}
if isFinished {
    // A script that uses Claude has no session to go to.
    if environment["CLAUDE_CODE_ENTRYPOINT"]?.hasPrefix("sdk") == true { exit(0) }
    // A terminal with a background server, such as Rex, does not give its app id to the session.
    let apps = ["Apple_Terminal": "com.apple.Terminal", "iTerm.app": "com.googlecode.iterm2", "vscode": "com.microsoft.VSCode",
                "ghostty": "com.mitchellh.ghostty", "rex": "com.superlogical.rex",
                "claude-desktop": "com.anthropic.claudefordesktop"]
    let terminal = environment["TERM_PROGRAM"] ?? ""
    request["agentdock_bundle"] = terminal == "rex" ? apps[terminal] : environment["__CFBundleIdentifier"] ?? apps[terminal]
    request["agentdock_rex"] = terminal == "rex" ? environment["REX_BLOCK"] : nil
    request["agentdock_iterm"] = environment["ITERM_SESSION_ID"]
    request["agentdock_tty"] = terminalDevice()
}
guard var line = try? JSONSerialization.data(withJSONObject: request) else { exit(0) }
line.append(0x0A)

let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : Wire.socketPath
let fd = socket(AF_UNIX, SOCK_STREAM, 0)
guard fd >= 0, Wire.withAddress(path, { connect(fd, $0, $1) }), Wire.writeAll(fd, line) else { exit(0) }

// There is nothing to answer, so the session does not wait.
if isFinished { exit(0) }

let transcript = Transcript(request: request)
let deadline = Date().addingTimeInterval(Wire.hookTimeout)
var reply = Data()
while !reply.contains(0x0A) {
    let left = deadline.timeIntervalSinceNow
    guard left > 0 else { exit(0) }
    var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    let ready = poll(&descriptor, 1, Int32(min(left, 0.5) * 1000) + 1)
    if ready == 0 {
        // Answered in the terminal: exit, so that the app removes the card.
        if transcript?.hasNewResult() == true { exit(0) }
        continue
    }
    if ready < 0 && errno == EINTR { continue }
    guard ready > 0 else { exit(0) }
    var buffer = [UInt8](repeating: 0, count: 4096)
    let n = read(fd, &buffer, buffer.count)
    guard n > 0 else { exit(0) }
    reply.append(contentsOf: buffer[0..<n])
}

let decision: [String: Any]
switch try? JSONDecoder().decode(Decision.self, from: reply) {
case .allow: decision = ["behavior": "allow"]
case .deny: decision = ["behavior": "deny", "message": "The user denied this request in AgentDock."]
case .answers(let answers):
    var updated = request["tool_input"] as? [String: Any] ?? [:]
    updated["answers"] = answers
    decision = ["behavior": "allow", "updatedInput": updated]
case .pass, nil: exit(0)
}
let output: [String: Any] = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]]
if let data = try? JSONSerialization.data(withJSONObject: output) {
    FileHandle.standardOutput.write(data)
}
