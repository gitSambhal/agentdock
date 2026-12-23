import Foundation

struct Question: Decodable {
    struct Option: Decodable {
        let label: String
        let description: String
        let preview: String?

        enum CodingKeys: CodingKey { case label, description, preview }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            label = try values.decode(String.self, forKey: .label)
            description = try values.decodeIfPresent(String.self, forKey: .description) ?? ""
            preview = try values.decodeIfPresent(String.self, forKey: .preview)
        }
    }

    let text: String
    let options: [Option]
    let multiSelect: Bool

    enum CodingKeys: String, CodingKey { case text = "question", options, multiSelect }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        text = try values.decode(String.self, forKey: .text)
        options = try values.decode([Option].self, forKey: .options)
        multiSelect = try values.decodeIfPresent(Bool.self, forKey: .multiSelect) ?? false
    }

    /// Returns nil when the card cannot show every part. Then the session shows the questions.
    static func parse(_ input: [String: Any]) -> [Question]? {
        guard let raw = input["questions"], JSONSerialization.isValidJSONObject(raw),
              let data = try? JSONSerialization.data(withJSONObject: raw),
              let questions = try? JSONDecoder().decode([Question].self, from: data),
              !questions.isEmpty,
              questions.allSatisfy({ !$0.options.isEmpty && $0.options.allSatisfy { $0.preview == nil } })
        else { return nil }
        return questions
    }
}

struct Request: Identifiable {
    let id = UUID()
    let deadline: Date
    let project: String
    let action: String
    let headline: String
    let detail: String
    /// Empty for a permission request.
    let questions: [Question]

    init?(json: Data, timeout: TimeInterval) {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let tool = root["tool_name"] as? String else { return nil }
        let input = root["tool_input"] as? [String: Any] ?? [:]
        let cwd = root["cwd"] as? String ?? ""
        func text(_ key: String) -> String? { input[key] as? String }
        if tool == "AskUserQuestion" {
            guard let questions = Question.parse(input) else { return nil }
            self.questions = questions
        } else {
            questions = []
        }
        let path = text("file_path") ?? text("notebook_path")

        let action: String, summary: String, detail: String
        switch tool {
        case "Bash":
            action = "Run"
            summary = text("command") ?? Self.pretty(input)
            detail = summary
        case "Edit":
            action = "Edit"
            summary = path ?? Self.pretty(input)
            if let path, let old = text("old_string"), let new = text("new_string") {
                let all = input["replace_all"] as? Bool == true ? " (all matches)" : ""
                detail = "\(path)\(all)\n\nRemove:\n\(old)\n\nAdd:\n\(new)"
            } else {
                detail = Self.pretty(input)
            }
        case "Write":
            action = "Write"
            summary = path ?? Self.pretty(input)
            detail = path.map { "\($0)\n\n\(text("content") ?? "")" } ?? Self.pretty(input)
        case let name where name.hasPrefix("mcp__"):
            action = "MCP"
            summary = name.dropFirst(5).replacingOccurrences(of: "__", with: " › ")
            detail = "\(name)\n\n\(Self.pretty(input))"
        default:
            action = tool
            summary = path ?? text("url") ?? text("query") ?? Self.pretty(input)
            detail = Self.pretty(input)
        }

        self.deadline = Date().addingTimeInterval(timeout)
        self.project = Self.visible(cwd.isEmpty ? "unknown" : (cwd as NSString).lastPathComponent)
        self.action = Self.visible(action)
        self.detail = Self.visible(detail)
        // The home folder is noise in a one-line path. The detail keeps the full path.
        let short = tool != "Bash" && path != nil
            ? summary.replacingOccurrences(of: cwd + "/", with: "")
            : summary
        let lines = Self.visible(short).trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "\n", maxSplits: 1)
        self.headline = (lines.first.map(String.init) ?? "") + (lines.count > 1 ? " …" : "")
    }

    private static func pretty(_ value: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(
            withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Shows control and invisible formatting characters, which can hide or reorder part of a command.
    static func visible(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in text.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control where scalar != "\n" && scalar != "\t", .format, .lineSeparator, .paragraphSeparator:
                out.append(contentsOf: "⟨U+\(String(scalar.value, radix: 16, uppercase: true))⟩".unicodeScalars)
            default:
                out.append(scalar)
            }
        }
        return String(out)
    }
}
