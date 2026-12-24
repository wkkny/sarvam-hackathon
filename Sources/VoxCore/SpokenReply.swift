import Foundation

public enum SpokenReply: Sendable {
    case yes, no, unclear

    // A transcript alone cannot distinguish "Yes." from misrecognised silence. Sensitive commands require a click.
    public static func read(_ text: String) -> Self {
        var words = text.lowercased().split { $0.isWhitespace || $0.isPunctuation }[...]
        let polite: Set<Substring> = ["please", "ji", "जी", "कृपया", "kripya", "ਜੀ", "জি", "જી"]
        while let first = words.first, polite.contains(first) { words.removeFirst() }
        while let last = words.last, polite.contains(last) { words.removeLast() }
        switch words.joined(separator: " ") {
        case "yes", "ok", "okay", "yep", "yeah", "go ahead", "yes go ahead", "do it", "yes do it", "allow",
             "हाँ", "हां", "हाँ कर दो", "हां कर दो", "कर दो", "haan", "han", "haan kar do", "kar do",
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
