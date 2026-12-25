import Foundation

/// A finished answer: a short summary, and the text that comes after it.
///
/// The summary is a part of the answer itself, so the app does not send the text to a model.
struct Answer {
    /// A longer summary ends after its last full sentence.
    static let maxSummary = 220
    /// Very long text makes the card slow.
    static let maxCharacters = 20_000

    /// The full answer.
    let text: AttributedString
    let summary: AttributedString
    /// What the user reads below the summary. It does not repeat a summary that is the start of the answer.
    let rest: AttributedString

    var plain: String { String(text.characters) }
    var plainSummary: String { String(summary.characters) }

    init(markdown: String) {
        let source = Request.visible(markdown).trimmingCharacters(in: .whitespacesAndNewlines)
        var shown = Self.styled(String(source.prefix(Self.maxCharacters)))
        let extra = source.count - Self.maxCharacters
        if extra > 0 { shown += AttributedString("\n… \(extra) more characters. See the session for the full text.") }
        let short = Self.cut(Self.styled(Self.summarySource(String(source.prefix(Self.maxCharacters)))))
        text = shown
        summary = short
        if String(shown.characters).hasPrefix(String(short.characters)) {
            let start = shown.characters.index(shown.startIndex, offsetBy: short.characters.count)
            rest = Self.trimmed(AttributedString(shown[start...]))
        } else {
            rest = shown
        }
    }

    // MARK: - Summary

    /// The Markdown of the summary: the TL;DR of the answer if it has one, or its first paragraph.
    private static func summarySource(_ source: String) -> String {
        let blocks = blocks(source)
        let label = #"^[#>*_\s]*(?:tl;?dr\b[*_:\s.-]*|summary[*_]*(?::[*_\s]*|\s*$))"#
        for (index, block) in blocks.enumerated() where !block.hasPrefix("```") {
            guard let range = block.range(of: label, options: [.regularExpression, .caseInsensitive]) else { continue }
            let text = block[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
            if let next = blocks.dropFirst(index + 1).first(where: isProse) { return next }
        }
        guard let first = blocks.firstIndex(where: isProse) else { return source.components(separatedBy: "\n").first ?? "" }
        // "I made two changes:" says nothing without the list.
        if blocks[first].hasSuffix(":"), blocks.indices.contains(first + 1), isProse(blocks[first + 1]) {
            return blocks[first] + "\n\n" + blocks[first + 1]
        }
        return blocks[first]
    }

    private static func isProse(_ block: String) -> Bool {
        !["```", "~~~", "|", "#", "---", "***"].contains { block.hasPrefix($0) }
    }

    /// The parts between empty lines. A heading is a part of its own, and code stays in one part.
    private static func blocks(_ source: String) -> [String] {
        var blocks: [String] = [], open: [String] = [], isCode = false
        func close() {
            if !open.isEmpty { blocks.append(open.joined(separator: "\n")) }
            open = []
        }
        for line in source.components(separatedBy: "\n") {
            let isFence = isFence(line)
            if isFence && !isCode { close() }
            if !isCode && !isFence && line.allSatisfy(\.isWhitespace) { close(); continue }
            if !isCode && heading(line) != nil {
                close()
                blocks.append(line)
                continue
            }
            open.append(isFence ? line.trimmingCharacters(in: .whitespaces) : line)
            if isFence {
                if isCode { close() }
                isCode.toggle()
            }
        }
        close()
        return blocks
    }

    private static func cut(_ text: AttributedString) -> AttributedString {
        let plain = String(text.characters)
        guard plain.count > maxSummary else { return text }
        var length = 0
        plain.enumerateSubstrings(in: plain.startIndex..., options: [.bySentences, .substringNotRequired]) { _, range, _, stop in
            let end = plain.distance(from: plain.startIndex, to: range.upperBound)
            if end > maxSummary { stop = true } else { length = end }
        }
        func prefix(_ count: Int) -> AttributedString {
            trimmed(AttributedString(text[..<text.characters.index(text.startIndex, offsetBy: count)]))
        }
        if length > 0 { return prefix(length) }
        let start = plain.prefix(maxSummary)
        let word = start.lastIndex(where: \.isWhitespace).map { plain.distance(from: plain.startIndex, to: $0) } ?? maxSummary
        return prefix(word) + AttributedString("…")
    }

    private static func trimmed(_ text: AttributedString) -> AttributedString {
        var text = text
        while let first = text.characters.first, first.isWhitespace { text.characters.removeFirst() }
        while let last = text.characters.last, last.isWhitespace { text.characters.removeLast() }
        return text
    }

    // MARK: - Markdown

    /// The text without the most usual Markdown signs. Headings are bold and code has the font of code.
    static func styled(_ source: String) -> AttributedString {
        var out: [AttributedString] = [], isCode = false
        for line in source.components(separatedBy: "\n") {
            if isFence(line) { isCode.toggle(); continue }
            if isCode {
                var code = AttributedString(line)
                code.inlinePresentationIntent = .code
                out.append(code)
            } else if let title = heading(line) {
                var text = inline(title)
                text.inlinePresentationIntent = .stronglyEmphasized
                out.append(text)
            } else if line.hasPrefix("|") {
                // The line below the names of the columns has no text.
                if line.allSatisfy({ "|-: \t".contains($0) }) { continue }
                let cells = line.trimmingCharacters(in: CharacterSet(charactersIn: "| \t")).components(separatedBy: "|")
                out.append(inline(cells.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " | ")))
            } else {
                out.append(inline(line.replacingOccurrences(of: #"^(\s*)[-*+] +"#, with: "$1• ", options: .regularExpression)))
            }
        }
        var text = AttributedString()
        for (index, line) in out.enumerated() { text += (index == 0 ? AttributedString() : AttributedString("\n")) + line }
        return trimmed(text)
    }

    private static func inline(_ line: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var text = try? AttributedString(markdown: line, options: options) else { return AttributedString(line) }
        // A click on the card opens the session, so it must not open a link.
        text.link = nil
        return text
    }

    private static func isFence(_ line: String) -> Bool {
        let line = line.drop(while: \.isWhitespace)
        return line.hasPrefix("```") || line.hasPrefix("~~~")
    }

    private static func heading(_ line: String) -> String? {
        line.range(of: "^#{1,6} +", options: .regularExpression).map { String(line[$0.upperBound...]) }
    }
}
