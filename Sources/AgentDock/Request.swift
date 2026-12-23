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
    let origin: Origin
    /// The question at the top of the card, for example "Run this command?".
    let ask: String
    /// The words between the project and the subject, for example "wants to run".
    let action: String
    /// One line: the command, the file or the tool.
    let subject: String
    /// The short text. The card shows its first two lines.
    let preview: String
    /// The full text.
    let detail: String
    /// True when the detail has "- " and "+ " lines.
    let isChange: Bool
    /// Empty for a permission request.
    let questions: [Question]
    /// The card says that the agent finished its answer. There is nothing to allow.
    let isFinished: Bool
    let session: String?
    let link: SessionLink?

    init?(json: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return nil }
        session = root["session_id"] as? String
        link = SessionLink(root: root)
        if root["hook_event_name"] as? String == "Stop" {
            let message = Self.visible(Self.plain(root["last_assistant_message"] as? String ?? ""))
            let lines = message.split(separator: "\n").map(String.init)
            origin = Origin(root: root)
            isFinished = true
            ask = "Claude finished"
            action = "finished:"
            subject = lines.first ?? "The answer is in the session."
            preview = subject
            detail = lines.isEmpty ? subject : message
            isChange = false
            questions = []
            return
        }
        isFinished = false
        guard let tool = root["tool_name"] as? String else { return nil }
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
        let shortPath = path.map { $0.hasPrefix(cwd + "/") ? String($0.dropFirst(cwd.count + 1)) : $0 }

        let ask: String, preview: String, detail: String
        var isChange = false
        switch tool {
        case "Bash":
            ask = "Run this command?"
            detail = text("command") ?? Self.pretty(input)
            preview = detail
        case "Edit":
            ask = "Make this edit?"
            if let path, let shortPath, let old = text("old_string"), let new = text("new_string") {
                isChange = true
                let all = input["replace_all"] as? Bool == true ? " (all matches)" : ""
                let removed = Self.lines(old), added = Self.lines(new)
                preview = "\(shortPath)\(all)\n\(removed.count) removed, \(added.count) added"
                detail = (["\(path)\(all)"] + removed.map { "- " + $0 } + added.map { "+ " + $0 }).joined(separator: "\n")
            } else {
                detail = Self.pretty(input)
                preview = shortPath ?? detail
            }
        case "Write":
            ask = "Write this file?"
            if let path, let shortPath, let content = text("content") {
                let count = Self.lines(content).count
                preview = "\(shortPath)\n\(count) \(count == 1 ? "line" : "lines")"
                detail = "\(path)\n\n\(content)"
            } else {
                detail = Self.pretty(input)
                preview = shortPath ?? detail
            }
        case let name where name.hasPrefix("mcp__"):
            ask = "Use this tool?"
            let short = name.dropFirst(5).replacingOccurrences(of: "__", with: " › ")
            preview = "\(short)\n\(Self.pretty(input, options: []))"
            detail = "\(short)\n\n\(Self.pretty(input))"
        default:
            ask = ["Read": "Read this file?", "WebFetch": "Open this page?", "WebSearch": "Search the web for this?"][tool]
                ?? "Allow \(tool)?"
            detail = Self.pretty(input)
            preview = shortPath ?? text("url") ?? text("query") ?? detail
        }

        origin = Origin(root: root)
        action = ["Bash": "wants to run", "Edit": "wants to edit", "Write": "wants to write", "Read": "wants to read",
                  "WebFetch": "wants to open", "WebSearch": "wants to search for"][tool] ?? "wants to use"
        let named = tool.hasPrefix("mcp__") || action != "wants to use" ? preview : tool
        let lines = Self.visible(named).split(separator: "\n")
        // A command with more lines must not look complete.
        subject = (lines.first.map(String.init) ?? tool) + (tool == "Bash" && lines.count > 1 ? " …" : "")
        self.ask = Self.visible(ask)
        self.preview = Self.visible(preview)
        self.detail = Self.visible(detail)
        self.isChange = isChange
    }

    /// The text of an answer without the most usual Markdown signs.
    static func plain(_ text: String) -> String {
        text.components(separatedBy: "\n").map { line in
            let line = line.replacingOccurrences(of: "^#{1,6} +", with: "", options: .regularExpression)
            let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            return (try? AttributedString(markdown: line, options: options)).map { String($0.characters) } ?? line
        }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func lines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        return (text.hasSuffix("\n") ? String(text.dropLast()) : text).components(separatedBy: "\n")
    }

    private static func pretty(_ value: [String: Any], options: JSONSerialization.WritingOptions = .prettyPrinted) -> String {
        guard let data = try? JSONSerialization.data(
            withJSONObject: value, options: options.union([.sortedKeys, .withoutEscapingSlashes])) else { return "" }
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
