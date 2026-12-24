import Foundation

/// Tidies dictated text without AI: takes out sounds such as "umm", and words said twice by accident.
/// When unsure it keeps the word, because the user may not notice that one is missing.
public enum SpokenText {
    public static func clean(_ text: String) -> String {
        let said = tokenize(text)
        var tokens = withoutFillers(said, isEnglish: isPlainlyEnglish(said, text))
        // Someone who says only "Hmm" means it.
        guard !tokens.isEmpty else { return text }
        tokens = withoutRepeats(tokens, isEnglish: isPlainlyEnglish(tokens, text))
        return join(tokens)
    }

    static func join(_ tokens: [Token]) -> String { tokens.map { $0.opening + $0.core + $0.closing + $0.space }.joined() }

    /// A word, the punctuation around it and the space after it.
    struct Token {
        var opening: String, core: String, closing: String, space: String
        var key: String { core.lowercased() }
        var endsSentence: Bool { closing.contains { ".!?।॥".contains($0) } && !isTrailingOff || space.contains(where: \.isNewline) }
        var isTrailingOff: Bool { closing.contains("…") || closing.contains("..") }
    }

    static func tokenize(_ text: String) -> [Token] {
        var tokens: [Token] = [], rest = text[...]
        while !rest.isEmpty {
            let word = rest.prefix { !$0.isWhitespace }
            rest = rest.dropFirst(word.count)
            let space = rest.prefix(while: \.isWhitespace)
            rest = rest.dropFirst(space.count)
            let opening = word.prefix(while: isPunctuation)
            let inner = word.dropFirst(opening.count)
            let closing = String(inner.reversed().prefix(while: isPunctuation).reversed())
            tokens.append(Token(opening: String(opening), core: String(inner.dropLast(closing.count)), closing: closing, space: String(space)))
        }
        return tokens
    }

    private static func isPunctuation(_ character: Character) -> Bool { character.isPunctuation }

    // MARK: Fillers

    private static var latinFiller: Regex<Substring> { /u+m+|u+h+m*|a+h+|e+r+m+|h+m{2,}|m{3,}/.ignoresCase() }
    private static let fillers: Set<String> = ["उम", "उम्म", "उम्मम", "अम्म", "अम्मम", "हम्म", "हम्मम", "उह", "अह", "உம்ம்", "ம்ம்", "ம்ம்ம்", "উম", "উমম", "উম্ম", "ઉમ", "ઉમ્મ", "ਉਮ", "ਉਮਮ"]
    /// Also letters or parts of words, so only a pause after them marks them as fillers.
    private static let fillersBeforePause: Set<String> = ["er", "अ", "अं", "आं"]

    private static func isFiller(_ token: Token, after previous: Token?, isEnglish: Bool) -> Bool {
        guard token.opening.isEmpty, !token.closing.contains(where: { "\"”’')-".contains($0) }) else { return false }
        // "UM" and "ER" are names. "100 Ah" is a battery.
        if token.core.count > 1, token.core == token.core.uppercased(), token.core != token.key { return false }
        if token.key == "ah", previous?.core.contains(where: \.isNumber) == true { return false }
        if fillers.contains(token.key) { return true }
        // How Sarvam often writes "umm" in English. In Hindi it is a mango.
        if fillersBeforePause.contains(token.key) || isEnglish && token.key == "aam" { return token.closing.hasPrefix(",") || token.isTrailingOff }
        return token.key.wholeMatch(of: latinFiller) != nil
    }

    private static func withoutFillers(_ tokens: [Token], isEnglish: Bool) -> [Token] {
        var kept: [Token] = [], capitalizesNext = false
        for token in tokens {
            guard isFiller(token, after: kept.last, isEnglish: isEnglish) else {
                var token = token
                if capitalizesNext, token.core == token.key { token.core = token.core.prefix(1).uppercased() + token.core.dropFirst() }
                capitalizesNext = false
                kept.append(token)
                continue
            }
            if kept.last?.endsSentence ?? true, token.core.first?.isUppercase == true { capitalizesNext = true }
            guard let last = kept.indices.last else { continue }
            // "We met, um." ends like "We met."
            if token.endsSentence, !kept[last].endsSentence {
                let marks = token.closing.filter { ".!?।॥".contains($0) }
                if !marks.isEmpty { kept[last].closing = kept[last].closing.filter { !",;:-–—".contains($0) } + marks }
            }
            if token.space.isEmpty || token.space.contains(where: \.isNewline) { kept[last].space = token.space }
        }
        return kept
    }

    // MARK: Repeats

    private static func words(_ text: String) -> Set<String> { Set(text.split(whereSeparator: \.isWhitespace).map(String.init)) }

    /// Nobody says these twice on purpose. Indian languages repeat many other words to mean something, as in
    /// "dheere dheere", "alag alag" and "kya kya", so only these are safe in every language.
    private static let neverDoubled = words("""
        i a an the and but or if of to for with at from by in on we you he she they my your our it was were are i'm i'll i've it's
        main mai mujhe maine hum humne aur lekin agar toh ki ka ke ko se
        मैं मुझे मैंने हम हमने और लेकिन अगर तो कि की का के को से में मी मला હું ਮੈਂ আমি আমার நான் எனக்கு నేను నాకు ನಾನು ನನಗೆ ഞാൻ എനിക്ക് ମୁଁ
        """)
    private static let numbers = words("""
        zero oh one two three four five six seven eight nine ten hundred thousand double triple
        ek do teen char chaar paanch panch chhe che saat aath nau das
        शून्य एक दो तीन चार पांच पाँच छह छः सात आठ नौ दस
        """)
    /// Often doubled on purpose in English.
    private static let doubledOnPurpose = words("""
        very really so super too much many more long far big little way old new high bye no nope yes yeah yep ok okay please
        hi hey hello well now never always again there that had is do go come wait stop left right good night blah ha haha knock chop thank thanks sorry
        """)
    /// Not Hindi words too, unlike "the", "to", "is" and "main".
    private static let englishOnly = words("let's on at i we you my your it and of for with this was have will can are a an i'm i'll please")

    private static func isPlainlyEnglish(_ tokens: [Token], _ text: String) -> Bool {
        AnswerLanguage.isEnglish(text) && tokens.contains { englishOnly.contains($0.key) }
    }

    private static func withoutRepeats(_ tokens: [Token], isEnglish: Bool) -> [Token] {
        var tokens = tokens, start = 0
        while start < tokens.count {
            // Longest first, so "I want to I want to" goes as one.
            let length = (1...5).reversed().first { isRepeat(in: tokens, at: start, length: $0, isEnglish: isEnglish) }
            guard let length else { start += 1; continue }
            // The first copy stays, with the punctuation that followed the second.
            let last = start + length - 1
            tokens[last].closing = tokens[last + length].closing
            tokens[last].space = tokens[last + length].space
            tokens.removeSubrange(start + length ..< start + 2 * length)
        }
        return tokens
    }

    private static func isRepeat(in tokens: [Token], at start: Int, length: Int, isEnglish: Bool) -> Bool {
        guard start + 2 * length <= tokens.count else { return false }
        let first = tokens[start ..< start + length], second = tokens[start + length ..< start + 2 * length]
        guard zip(first, second).allSatisfy({ $0.key == $1.key && !$0.key.isEmpty }),
              // Quotes, brackets and the end of a sentence show that both were meant.
              (first + second.dropLast()).allSatisfy({ !$0.endsSentence && $0.closing.allSatisfy { ",…-–—.".contains($0) } }),
              (first + second).allSatisfy({ $0.opening.isEmpty && !$0.core.contains(where: \.isNumber) && !numbers.contains($0.key) }) else { return false }
        guard length == 1, let one = first.first, let two = second.first else {
            // "bye bye bye bye" and "thank you thank you" are meant.
            return Set(first.map(\.key)).count > 1 && !first.allSatisfy { doubledOnPurpose.contains($0.key) || $0.key == "you" || $0.key == "on" }
        }
        // "A A" can be letters being spelled out.
        if one.key == "a" { return one.core == "a" || two.core == "a" }
        if neverDoubled.contains(one.key) { return true }
        // Names such as "Duran Duran" start with a capital.
        return isEnglish && two.core == two.key && one.key.count > 1 && !doubledOnPurpose.contains(one.key)
    }
}
