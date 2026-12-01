import SwiftUI

/// Small Markdown renderer for AI documents: headings, lists, quotes, rules, bold/italic.
struct MarkdownView: View {
    let text: String

    var body: some View {
        let blocks = MarkdownBlock.parse(text)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(blocks.indices, id: \.self) { index in
                view(for: blocks[index])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let content):
            Text(Self.inline(content))
                .font(Self.headingFont(level))
                .padding(.top, level <= 2 ? 8 : 4)
        case .bullet(let indent, let content):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(indent == 0 ? "•" : "◦")
                Text(Self.inline(content))
            }
            .padding(.leading, CGFloat(indent) * 16)
        case .numbered(let indent, let number, let content):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(number).monospacedDigit()
                Text(Self.inline(content))
            }
            .padding(.leading, CGFloat(indent) * 16)
        case .quote(let content):
            Text(Self.inline(content))
                .italic()
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    Rectangle().fill(Color.secondary.opacity(0.5)).frame(width: 3)
                }
        case .rule:
            Divider()
        case .paragraph(let content):
            Text(Self.inline(content))
        case .space:
            Color.clear.frame(height: 2)
        }
    }

    static func headingFont(_ level: Int) -> Font {
        switch level {
        case ...1: return Font.title2.bold()
        case 2: return Font.title3.bold()
        default: return Font.headline
        }
    }

    static func inline(_ string: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: string, options: options)) ?? AttributedString(string)
    }
}

enum MarkdownBlock: Equatable {
    case heading(Int, String)
    case bullet(Int, String)
    case numbered(Int, String, String)
    case quote(String)
    case rule
    case paragraph(String)
    case space

    static func parse(_ text: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let leading = rawLine.prefix { $0 == " " || $0 == "\t" }.count
            let indent = min(leading / 2, 4)
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.isEmpty {
                if blocks.last != .space && !blocks.isEmpty { blocks.append(.space) }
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
                blocks.append(.bullet(indent, String(line.dropFirst(2))))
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
