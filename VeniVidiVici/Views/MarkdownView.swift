import SwiftUI

/// The pieces a reply is made of.
enum MarkdownBlock: Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case item(marker: String, indent: Int, text: String)
    case code(String)
    case quote(String)
    case table(header: [String], rows: [[String]])
    case divider

    /// Splits Markdown into blocks. Inline styling is left to `AttributedString`.
    static func parse(_ markdown: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var code: [String]?

        func flushParagraph() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: "\n")))
                paragraph = []
            }
        }

        let lines = markdown.components(separatedBy: "\n")
        var skipped = 0
        for (number, rawLine) in lines.enumerated() {
            if skipped > 0 {
                skipped -= 1
                continue
            }
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                if let lines = code {
                    blocks.append(.code(lines.joined(separator: "\n")))
                    code = nil
                } else {
                    flushParagraph()
                    code = []
                }
                continue
            }
            if code != nil {
                code?.append(rawLine)
                continue
            }
            if trimmed.isEmpty {
                flushParagraph()
                continue
            }
            // A table: a row of cells, a row of dashes, then the rows.
            if trimmed.hasPrefix("|"), number + 1 < lines.count, isTableRule(lines[number + 1]) {
                let header = cells(trimmed)
                var rows: [[String]] = []
                var next = number + 2
                while next < lines.count, lines[next].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    let row = cells(lines[next])
                    // Every row gets as many cells as the header.
                    rows.append((0..<header.count).map { $0 < row.count ? row[$0] : "" })
                    next += 1
                }
                flushParagraph()
                blocks.append(.table(header: header, rows: rows))
                skipped = next - number - 1
                continue
            }
            if trimmed.count >= 3, Set(trimmed).isSubset(of: ["-", "*", "_"]), Set(trimmed).count == 1 {
                flushParagraph()
                blocks.append(.divider)
                continue
            }
            if trimmed.hasPrefix("#") {
                let level = trimmed.prefix { $0 == "#" }.count
                let text = trimmed.dropFirst(level)
                if level <= 6, text.hasPrefix(" ") {
                    flushParagraph()
                    blocks.append(.heading(level: level, text: text.trimmingCharacters(in: .whitespaces)))
                    continue
                }
            }
            if trimmed.hasPrefix(">") {
                flushParagraph()
                blocks.append(.quote(trimmed.dropFirst().trimmingCharacters(in: .whitespaces)))
                continue
            }
            let indent = rawLine.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } / 2
            if let first = trimmed.first, "-*+".contains(first), trimmed.dropFirst().hasPrefix(" ") {
                flushParagraph()
                blocks.append(.item(marker: "•", indent: indent, text: trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces)))
                continue
            }
            let digits = trimmed.prefix { $0.isNumber }
            if !digits.isEmpty, digits.count <= 3 {
                let rest = trimmed.dropFirst(digits.count)
                if rest.hasPrefix(". ") || rest.hasPrefix(") ") {
                    flushParagraph()
                    blocks.append(.item(marker: digits + ".", indent: indent, text: rest.dropFirst(2).trimmingCharacters(in: .whitespaces)))
                    continue
                }
            }
            paragraph.append(trimmed)
        }
        if let lines = code {
            blocks.append(.code(lines.joined(separator: "\n")))
        }
        flushParagraph()
        return blocks
    }

    private static func cells(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isTableRule(_ line: String) -> Bool {
        let parts = cells(line)
        return line.contains("-") && !parts.isEmpty && parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0 == "-" || $0 == ":" }
        }
    }
}

struct MarkdownView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(inline(text))
                .font(Theme.title(level == 1 ? 19 : level == 2 ? 16.5 : 14.5))
                .padding(.top, 4)
        case .paragraph(let text):
            Text(inline(text))
                .font(Theme.body(14))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        case .item(let marker, let indent, let text):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(marker)
                    .font(Theme.body(14, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .frame(minWidth: 12, alignment: .trailing)
                Text(inline(text))
                    .font(Theme.body(14))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(min(indent, 4)) * 14)
        case .code(let text):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(.system(size: 12.5, design: .monospaced))
                    .padding(11)
            }
            .background(Theme.text.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .quote(let text):
            HStack(spacing: 9) {
                Rectangle().fill(Theme.accent).frame(width: 3)
                Text(inline(text))
                    .font(Theme.body(14))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .table(let header, let rows):
            Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                        Text(inline(cell))
                            .font(Theme.body(13, weight: .bold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Rectangle().fill(Theme.border).frame(height: 1)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            Text(inline(cell))
                                .font(Theme.body(13))
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        case .divider:
            Rectangle().fill(Theme.border).frame(height: 1).padding(.vertical, 2)
        }
    }

    private func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
