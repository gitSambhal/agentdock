import Foundation

/// Claude Code does not stop the hook when the user answers in the terminal.
/// The session transcript shows the answer: the tool call gets a result.
/// The transcript format is not documented. If it changes, the card stays until the timeout.
final class Transcript {
    private static let tailBytes: UInt64 = 4 << 20
    private let file: FileHandle
    private let tool: String
    private let input: [String: Any]
    private var partialLine = Data()
    /// Calls that match this request and have no result yet.
    private var openCalls: Set<String> = []

    init?(request: [String: Any]) {
        guard let path = request["transcript_path"] as? String,
              let tool = request["tool_name"] as? String,
              let input = request["tool_input"] as? [String: Any],
              let file = FileHandle(forReadingAtPath: path) else { return nil }
        self.file = file
        self.tool = tool
        self.input = input
        if let size = try? file.seekToEnd() { try? file.seek(toOffset: size > Self.tailBytes ? size - Self.tailBytes : 0) }
        // The same command can be in the history with a result. This first read ignores those calls.
        _ = hasNewResult()
    }

    /// Reads the new lines. Returns true when a matching call got its result.
    func hasNewResult() -> Bool {
        guard let data = try? file.readToEnd(), !data.isEmpty else { return false }
        partialLine.append(data)
        guard let end = partialLine.lastIndex(of: 0x0A) else { return false }
        let lines = partialLine[..<end].split(separator: 0x0A)
        partialLine = Data(partialLine[(end + 1)...])

        var found = false
        for line in lines {
            guard let entry = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let message = entry["message"] as? [String: Any],
                  let blocks = message["content"] as? [[String: Any]] else { continue }
            for block in blocks {
                switch block["type"] as? String {
                case "tool_use":
                    if block["name"] as? String == tool, let written = block["input"],
                       Self.covers(input, written), let id = block["id"] as? String { openCalls.insert(id) }
                case "tool_result":
                    if let id = block["tool_use_id"] as? String, openCalls.remove(id) != nil { found = true }
                default: break
                }
            }
        }
        return found
    }

    /// True when the hook input has everything in the transcript input. The hook input can also have default values.
    private static func covers(_ hook: Any, _ written: Any) -> Bool {
        if let written = written as? [String: Any], let hook = hook as? [String: Any] {
            return written.allSatisfy { key, value in hook[key].map { covers($0, value) } ?? false }
        }
        if let written = written as? [Any], let hook = hook as? [Any] {
            return written.count == hook.count && zip(hook, written).allSatisfy { covers($0, $1) }
        }
        return (hook as AnyObject).isEqual(written)
    }
}
