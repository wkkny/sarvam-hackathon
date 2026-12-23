import SwiftUI

/// Shows an agent's Markdown: headings, lists, code and paragraphs. Links are shown but cannot be clicked,
/// because Vox only opens addresses it made itself.
struct MarkdownText: View {
    let text: String

    var body: some View {
        // Lazy, because an agent can send a lot of text.
        LazyVStack(alignment: .leading, spacing: 8) {
            ForEach(Array(Self.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let text): Text(Self.inline(text)).font(Typeface.sans.font(15, weight: 600)).padding(.top, 4)
                case .paragraph(let text): Text(Self.inline(text)).lineSpacing(3)
                case .item(let marker, let text, let depth):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(marker).monospacedDigit().opacity(0.7)
                        Text(Self.inline(text)).lineSpacing(3)
                    }
                    .padding(.leading, CGFloat(depth) * 16)
                case .code(let text):
                    ScrollView(.horizontal) { Text(text).font(Typeface.mono.font(12)).padding(10) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.primary.opacity(0.08), in: .rect(cornerRadius: 6))
                }
            }
        }
        .font(Typeface.sans.font(14))
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .environment(\.openURL, OpenURLAction { _ in .discarded })
    }

    enum Block: Equatable {
        case heading(String), paragraph(String), item(String, String, depth: Int), code(String)
    }

    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = [], paragraph: [String] = [], code: [String]?
        func endParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))) }
            paragraph = []
        }
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if let lines = code { blocks.append(.code(lines.joined(separator: "\n"))) } else { endParagraph() }
                code = code == nil ? [] : nil
            } else if code != nil {
                code?.append(line)
            } else if trimmed.isEmpty {
                endParagraph()
            } else if let match = trimmed.wholeMatch(of: /#{1,6}\s+(.+)/) {
                endParagraph()
                blocks.append(.heading(String(match.1)))
            } else if let match = trimmed.wholeMatch(of: /([-*+]|\d{1,3}[.)])\s+(.+)/) {
                endParagraph()
                let marker = String(match.1), indent = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
                blocks.append(.item(marker.first?.isNumber == true ? marker : "•", String(match.2), depth: min(3, indent / 2)))
            } else if trimmed.hasPrefix("|") {
                // A table keeps its columns in a fixed-width font.
                endParagraph()
                if case .code(let above) = blocks.last { blocks[blocks.count - 1] = .code(above + "\n" + trimmed) } else { blocks.append(.code(trimmed)) }
            } else {
                paragraph.append(trimmed)
            }
        }
        endParagraph()
        if let code { blocks.append(.code(code.joined(separator: "\n"))) }
        return blocks
    }

    private static func inline(_ text: String) -> AttributedString {
        guard var result = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return .init(text) }
        for run in result.runs.reversed() {
            guard let link = run.link else { continue }
            let address = link.absoluteString, isShown = String(result[run.range].characters) == address
            result[run.range].link = nil
            // Say where it goes, so the label cannot mislead.
            if !isShown { result.insert(AttributedString(" (\(address))"), at: run.range.upperBound) }
        }
        return result
    }
}

/// The full text of something an agent said.
struct MessagePage: View {
    let model: AppModel
    let item: HistoryItem

    var body: some View {
        PageLayout(title: item.sender ?? L("History")) {
            VStack(alignment: .leading, spacing: 16) {
                Button { model.reading = nil } label: { Label(L("Back"), systemImage: "chevron.left") }.buttonStyle(.quiet)
                Text(item.command).role(.heading).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                if let details = item.details { MarkdownText(text: details) }
            }
        }
    }
}
