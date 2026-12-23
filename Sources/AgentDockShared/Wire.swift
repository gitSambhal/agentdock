import Foundation

/// The hook sends one line of JSON. The app replies with one line of JSON, which is a Decision.
public enum Decision: Codable, Equatable {
    case allow, deny
    /// Question text to the label of the selected option.
    case answers([String: String])
    /// No decision: Claude Code uses its normal prompt.
    case pass
}

public enum Wire {
    /// Seconds without any action before the app hands the visible request back.
    public static let appTimeout: TimeInterval = 60
    /// Limit for the full life of a request. Shorter than the 600 s hook timeout in settings.json.
    public static let hookTimeout: TimeInterval = 590

    public static var folder: String { NSHomeDirectory() + "/Library/Application Support/AgentDock" }
    public static var socketPath: String { folder + "/agent.sock" }
    /// The copy of the hook that Claude Code runs. The path is the same wherever the app is.
    public static var hookPath: String { folder + "/agentdock-hook" }

    /// Calls bind or connect with a Unix socket address. Returns false when the path is too long or the call fails.
    public static func withAddress(_ path: String, _ call: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Bool {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return false }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                call($0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
            }
        }
    }

    public static func writeAll(_ fd: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { buffer in
            var sent = 0
            while sent < buffer.count {
                let n = write(fd, buffer.baseAddress! + sent, buffer.count - sent)
                if n < 0 && errno == EINTR { continue }
                if n <= 0 { return false }
                sent += n
            }
            return true
        }
    }
}
