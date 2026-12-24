import Foundation

public enum SpokenReply: Sendable {
    case yes, no, unclear

    // A transcript alone cannot distinguish "Yes." from misrecognised silence. Sensitive commands require a click.
    public static func read(_ text: String) -> Self {
        // "Haan?" asks what was meant.
        guard !text.contains(where: { "?？".contains($0) }) else { return .unclear }
        var words = text.lowercased().split { $0.isWhitespace || $0.isPunctuation }[...]
        let polite: Set<Substring> = ["please", "ji", "जी", "कृपया", "kripya", "ਜੀ", "জি", "જી"]
        while let first = words.first, polite.contains(first) { words.removeFirst() }
        while let last = words.last, polite.contains(last) { words.removeLast() }
        // "Haan, haan."
        if words.allSatisfy({ $0 == words.first }) { words = words.prefix(1) }
        switch words.joined(separator: " ") {
        case "yes", "ok", "okay", "yep", "yeah", "go ahead", "yes go ahead", "do it", "yes do it", "allow", "allow it", "yes allow it", "sure", "ok go ahead", "okay go ahead", "run it", "yes run it",
             "हाँ", "हां", "हाँ कर दो", "हां कर दो", "कर दो", "haan", "han", "haan kar do", "kar do",
             "चला दो", "हाँ चला दो", "हां चला दो", "ठीक है", "हाँ ठीक है", "हां ठीक है", "chala do", "haan chala do", "theek hai", "thik hai", "haan theek hai",
             "ঠিক আছে", "ઠીક છે", "ठीक आहे", "ਠੀਕ ਹੈ", "ଠିକ୍ ଅଛି", "சரி", "సరే", "ಸರಿ", "ശരി",
             "হ্যাঁ", "হ্যাঁ করুন", "hyan", "hya", "hae", "hyaa", "હા", "haa",
             "ಹೌದು", "haudu", "howdu", "അതെ", "athe", "athey",
             "हो", "होय", "ho", "hoy", "ହଁ", "hanh", "ਹਾਂ", "ਹਾਂਜੀ", "haanji",
             "ஆம்", "ஆமாம்", "aam", "aama", "aamaa", "aamam", "amaam", "అవును", "avunu":
            return .yes
        case "no", "nope", "deny", "don t", "do not", "no thanks",
             "नहीं", "नही", "मत करो", "nahi", "nahin", "mat karo",
             "না", "na", "ના", "નહીં", "ಇಲ್ಲ", "illa", "ഇല്ല", "വേണ്ട", "venda",
             "नाही", "नको", "nako", "ନା", "ନାହିଁ", "ਨਹੀਂ", "ਨਹੀ",
             "இல்லை", "வேண்டாம்", "illai", "vendam", "కాదు", "వద్దు", "kaadu", "kadu", "vaddu":
            return .no
        default: return .unclear
        }
    }
}
