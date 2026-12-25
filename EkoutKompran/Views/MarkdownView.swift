import SwiftUI

/// Small Markdown renderer for AI documents: headings, lists, quotes, tables, code, rules, bold/italic.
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
        case .code(let content):
            Text(content)
                .font(.callout.monospaced())
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        case .table(let header, let rows):
            MarkdownTable(header: header, rows: rows)
                .padding(.vertical, 4)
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

/// A table: its columns share the width of the screen; past three, it scrolls sideways.
private struct MarkdownTable: View {
    let header: [String]
    let rows: [[String]]

    var body: some View {
        if header.count <= 3 {
            grid
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                grid.frame(width: CGFloat(header.count) * 150)
            }
        }
    }

    private var grid: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow { cells(header, bold: true) }
            ForEach(rows.indices, id: \.self) { index in
                Divider()
                GridRow { cells(rows[index], bold: false) }
            }
        }
        .font(.callout)
        .padding(12)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }

    private func cells(_ texts: [String], bold: Bool) -> some View {
        ForEach(texts.indices, id: \.self) { index in
            Text(MarkdownView.inline(texts[index]))
                .fontWeight(bold ? .semibold : .regular)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
