import Foundation

/// The parts of a Markdown text, as the AI models write them.
enum MarkdownBlock: Equatable {
    case heading(Int, String)
    case bullet(Int, String)
    case numbered(Int, String, String)
    case quote(String)
    case rule
    case paragraph(String)
    case code(String)
    case table([String], [[String]])
    case space

    static func parse(_ text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        let lines = text.components(separatedBy: .newlines)
        var next = 0
        while next < lines.count {
            let rawLine = lines[next]
            next += 1
            let leading = rawLine.prefix { $0 == " " || $0 == "\t" }.count
            let indent = min(leading / 2, 4)
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.isEmpty {
                if blocks.last != .space && !blocks.isEmpty { blocks.append(.space) }
                continue
            }
            if line.hasPrefix("```") {
                var code: [String] = []
                while next < lines.count, !lines[next].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[next])
                    next += 1
                }
                next += 1
                blocks.append(.code(code.joined(separator: "\n")))
                continue
            }
            if line.hasPrefix("|"), next < lines.count, isSeparator(lines[next]) {
                let header = cells(line)
                next += 1
                var rows: [[String]] = []
                while next < lines.count, lines[next].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    // As many cells as there are columns, whatever the model wrote.
                    let row = Array(cells(lines[next]).prefix(header.count))
                    rows.append(row + Array(repeating: "", count: header.count - row.count))
                    next += 1
                }
                blocks.append(.table(header, rows))
                continue
            }
            if line == "---" || line == "***" || line == "___" {
                blocks.append(.rule)
                continue
            }
            if line.hasPrefix("#") {
                let level = line.prefix { $0 == "#" }.count
                let content = line.dropFirst(level).trimmingCharacters(in: .whitespaces)
                if level <= 6, !content.isEmpty {
                    blocks.append(.heading(level, content))
                    continue
                }
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") || line.hasPrefix("+ ") {
                blocks.append(.bullet(indent, checkbox(String(line.dropFirst(2)))))
                continue
            }
            if line.hasPrefix(">") {
                blocks.append(.quote(line.dropFirst().trimmingCharacters(in: .whitespaces)))
                continue
            }
            if let numbered = numberedItem(line) {
                blocks.append(.numbered(indent, numbered.number, numbered.content))
                continue
            }
            blocks.append(.paragraph(line))
        }
        while blocks.last == .space { blocks.removeLast() }
        return blocks
    }

    /// "[ ] À faire" → "☐ À faire"
    private static func checkbox(_ item: String) -> String {
        if item.hasPrefix("[ ] ") { return "☐ " + item.dropFirst(4) }
        if item.lowercased().hasPrefix("[x] ") { return "☑ " + item.dropFirst(4) }
        return item
    }

    /// The line under the header of a table: "|---|:--:|"
    private static func isSeparator(_ line: String) -> Bool {
        let text = line.trimmingCharacters(in: .whitespaces)
        return text.hasPrefix("|") && text.contains("-") && text.allSatisfy { "|-: ".contains($0) }
    }

    /// "| a | b \\| c |" → ["a", "b | c"]
    private static func cells(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\|", with: "\u{1}")
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") { text.removeLast() }
        return text.split(separator: "|", omittingEmptySubsequences: false).map {
            $0.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "\u{1}", with: "|")
                .replacingOccurrences(of: "<br>", with: "\n")
        }
    }

    private static func numberedItem(_ line: String) -> (number: String, content: String)? {
        let digits = line.prefix { $0.isNumber }
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        let rest = line.dropFirst(digits.count)
        guard let marker = rest.first, marker == "." || marker == ")" else { return nil }
        let content = rest.dropFirst()
        guard content.first == " " else { return nil }
        return ("\(digits).", content.trimmingCharacters(in: .whitespaces))
    }
}
