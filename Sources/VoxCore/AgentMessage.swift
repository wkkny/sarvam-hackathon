import Foundation

/// Something an agent says or asks through `vox`, cleaned up so it is safe to show.
public struct AgentMessage: Sendable, Equatable, Identifiable {
    public static let unknownSender = "An agent"

    public let id: UUID
    public let isQuestion: Bool
    /// Shown in the pill. For a question, always all of it.
    public let text: String
    /// Read aloud. Never more than a few sentences.
    public let spoken: String
    /// Markdown for anyone who wants more. Nil if the pill already shows everything.
    public let details: String?
    public let sender: String
    public let language: String

    /// Nil if there is nothing to show.
    public init?(_ request: CLIRequest) {
        let whole = (request.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let line = Self.oneLine(whole)
        guard !line.isEmpty else { return nil }
        id = UUID()
        isQuestion = request.command == .ask
        spoken = Self.short(line)
        text = isQuestion ? line : spoken
        let extra = request.details.map(Self.clean)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rest = text == line ? "" : Self.clean(whole)
        let both = [rest, extra].filter { !$0.isEmpty }.joined(separator: "\n\n")
        details = both.isEmpty ? nil : both
        let name = String(Self.oneLine(request.from ?? "").prefix(30))
        sender = name.isEmpty ? Self.unknownSender : name
        language = request.language ?? "en-IN"
    }

    /// Whole sentences up to about 15 seconds of speech, or a cut at a word if the first one is too long.
    static func short(_ text: String, limit: Int = 240) -> String {
        guard text.count > limit else { return text }
        var end: String.Index?
        text.enumerateSubstrings(in: text.startIndex..., options: [.bySentences, .substringNotRequired]) { _, range, _, stop in
            if text.distance(from: text.startIndex, to: range.upperBound) <= limit { end = range.upperBound } else { stop = true }
        }
        if let end { return text[..<end].trimmingCharacters(in: .whitespaces) }
        let cut = text.prefix(limit - 1)
        return (cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut) + "…"
    }

    static func oneLine(_ text: String) -> String {
        clean(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Drops invisible characters that could make text read differently from what it says, such as right-to-left marks.
    /// Keeps the two joiners that Indian scripts need.
    static func clean(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control where scalar != "\n" && scalar != "\t": continue
            case .format where scalar.value != 0x200C && scalar.value != 0x200D: continue
            default: result.append(scalar)
            }
        }
        return String(result)
    }
}
