import Foundation

/// A name or word the user wants recognised. It can also be short for something, such as "standup" for "Slack".
public struct Word: Codable, Identifiable, Equatable, Sendable {
    public var id: String { text.lowercased() }
    public let text: String
    public let shortFor: String?

    /// Sarvam's limit for one keyterm.
    public static let maximumLength = 64

    public init?(_ text: String, shortFor: String? = nil) {
        func clean(_ value: String?) -> String? {
            let value = value?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        guard let text = clean(text), text.count <= Self.maximumLength else { return nil }
        self.text = text
        self.shortFor = clean(shortFor).map { String($0.prefix(200)) }
    }
}

/// Applies the user's words to a transcript on the Mac.
///
/// This was first left to the LLM, which then opened the wrong app for unrelated commands. Fixed rules do not.
public struct WordBook: Sendable {
    private struct Entry { let word: Word; let sound: String; let consonants: String; let size: Int }
    private let entries: [Entry]

    public init(_ words: [Word]) {
        entries = words.map { word in
            let sound = Self.sound(word.text)
            return Entry(word: word, sound: sound, consonants: Self.consonants(sound), size: word.text.split(separator: " ").count)
        }
    }

    /// Fixes the user's words where they were misheard, such as "Black Cell" for "Blaxel".
    public func correct(_ transcript: String) -> String { replace(in: transcript) { $0.text } }

    /// Swaps words for what they are short for. Give this to the router, and show the user `correct`.
    public func expand(_ transcript: String) -> String { replace(in: transcript) { $0.shortFor ?? $0.text } }

    private func replace(in transcript: String, with replacement: (Word) -> String) -> String {
        // Line by line, so line breaks stay.
        transcript.split(separator: "\n", omittingEmptySubsequences: false).map { replace(inLine: $0, with: replacement) }.joined(separator: "\n")
    }

    private func replace(inLine line: Substring, with replacement: (Word) -> String) -> String {
        var tokens = line.split(separator: " ").map(String.init)
        var start = 0
        while start < tokens.count {
            // A misheard name is often split into one more word than it has.
            let longest = min((entries.map(\.size).max() ?? 0) + 1, tokens.count - start)
            for length in stride(from: longest, to: 0, by: -1) {
                let window = tokens[start..<(start + length)].joined(separator: " ")
                guard let entry = entries.first(where: { matches($0, window, tokens: length) }) else { continue }
                let text = replacement(entry.word)
                // Already right, and a word such as "C#" ends in punctuation of its own.
                if window.contains(text) { break }
                let opening = window.prefix { $0.isPunctuation }, ending = window.reversed().prefix { $0.isPunctuation }.reversed()
                tokens.replaceSubrange(start..<(start + length), with: [opening + text + String(ending)])
                break
            }
            start += 1
        }
        return tokens.joined(separator: " ")
    }

    private func matches(_ entry: Entry, _ window: String, tokens: Int) -> Bool {
        if AppIndex.normalize(window) == AppIndex.normalize(entry.word.text) { return true }
        // Short words sound like too many others, so they must match exactly.
        guard entry.consonants.count >= 4, tokens <= entry.size + 1 else { return false }
        let sound = Self.sound(window)
        return Self.consonants(sound) == entry.consonants
            && AppIndex.distance(sound, entry.sound) <= max(2, entry.sound.count / 4)
    }

    /// Spells a word roughly as it sounds, for Latin-script Indian and English names.
    static func sound(_ text: String) -> String {
        var sound = AppIndex.normalize(text)
        for (from, to) in [("ph", "f"), ("x", "ks"), ("ck", "k"), ("q", "k"), ("ce", "se"), ("ci", "si"), ("cy", "sy"), ("ch", "C"), ("c", "k"), ("w", "v"), ("z", "j")] {
            sound = sound.replacingOccurrences(of: from, with: to)
        }
        return sound.reduce(into: "") { result, letter in
            if letter == "h", let last = result.last, "kgtdbsj".contains(last) { return }
            if letter != result.last { result.append(letter) }
        }
    }

    static func consonants(_ sound: String) -> String {
        guard let first = sound.first else { return "" }
        let vowels = "aeiouy"
        return (vowels.contains(first) ? "a" : String(first)) + sound.dropFirst().filter { !vowels.contains($0) }
    }
}

public enum WordSuggestions {
    /// Names the user keeps saying that Vox does not know yet.
    ///
    /// Sarvam capitalises names, so this looks for capitalised words that are not first in the sentence and
    /// appear in at least two commands. They are only suggested: a misheard word must not teach itself.
    public static func find(in commands: [String], known: [String], limit: Int = 6) -> [String] {
        let known = Set(known.flatMap { $0.lowercased().split(separator: " ").map(String.init) })
        var counts: [String: (text: String, count: Int)] = [:]
        for command in Set(commands.map { $0.trimmingCharacters(in: .punctuationCharacters) }) {
            let words = command.split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
            for word in Set(words.dropFirst()) where word.count >= 3 && word.first!.isUppercase && !known.contains(word.lowercased()) {
                counts[word.lowercased(), default: (word, 0)].count += 1
            }
        }
        return counts.values.filter { $0.count >= 2 }
            .sorted { ($0.count, $1.text) > ($1.count, $0.text) }
            .prefix(limit).map(\.text)
    }
}
