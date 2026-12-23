/// A language Vox can answer in and show its interface in.
public enum AnswerLanguage: String, CaseIterable, Identifiable, Sendable {
    case spoken, english, hinglish, hindi, bengali, gujarati, kannada, malayalam, marathi, odia, punjabi, tamil, telugu

    public var id: Self { self }

    /// Each language in its own script, so people can find theirs.
    public var title: String {
        switch self {
        case .spoken: "Auto-detect"
        case .english: "English"
        case .hinglish: "Hinglish"
        case .hindi: "हिन्दी"
        case .bengali: "বাংলা"
        case .gujarati: "ગુજરાતી"
        case .kannada: "ಕನ್ನಡ"
        case .malayalam: "മലയാളം"
        case .marathi: "मराठी"
        case .odia: "ଓଡ଼ିଆ"
        case .punjabi: "ਪੰਜਾਬੀ"
        case .tamil: "தமிழ்"
        case .telugu: "తెలుగు"
        }
    }

    /// The tag used to pick a voice. Nil when the model has to say which language it used.
    var tag: String? {
        switch self {
        case .spoken: nil
        case .english: "en-IN"
        case .hinglish, .hindi: "hi-IN"
        case .bengali: "bn-IN"
        case .gujarati: "gu-IN"
        case .kannada: "kn-IN"
        case .malayalam: "ml-IN"
        case .marathi: "mr-IN"
        case .odia: "od-IN"
        case .punjabi: "pa-IN"
        case .tamil: "ta-IN"
        case .telugu: "te-IN"
        }
    }

    /// The language's code for macOS, such as `hi`. It writes Odia as `or`, where Sarvam's REST API uses `od`.
    public var localeCode: String {
        switch self {
        case .odia: "or"
        case .hinglish: "en"
        default: tag.map { String($0.prefix(2)) } ?? "en"
        }
    }

    /// The language to answer this command in. English gets English, whatever language is chosen.
    /// Decided here because the model, offered both, answered some Hinglish in English.
    func answering(_ command: String) -> AnswerLanguage {
        self != .spoken && Self.isEnglish(command) ? .english : self
    }

    /// Whether a command is all English. Hinglish is caught by its small words, so names and foods do not matter.
    static func isEnglish(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter(\.properties.isAlphabetic)
        guard !letters.isEmpty, letters.allSatisfy({ $0.value < 0x250 }) else { return false }
        return hindiWords.isDisjoint(with: text.lowercased().split { !$0.isLetter }.map(String.init))
    }

    /// Common Hindi words in English letters. None is also an everyday English word.
    private static let hindiWords = Set("""
        kya kyu kyun kyon kaise kaisa kaisi kab kahan kaun kaunsa kaunsi kitna kitne kitni hai hain hota hoti hote tha \
        ka ki ke ko se mein aur batao bata bataiye bataao samjhao samjha kholo khol kholke chalao chala chalu karo kar \
        karna karke karta karti raha rahe rahi mujhe mera meri mere aap aapka tum tumhara yaad dilana dilao baad matlab \
        nahi nahin wala wali wale liye lagao laga dikhao dikha bolo dhoondo dhundo yeh woh aaj abhi accha acha ahe
        """.split(separator: " ").map(String.init))

    private var name: String {
        switch self {
        case .spoken: "the user's language"
        case .hinglish: "Hinglish (everyday Hindi in English letters, never Devanagari)"
        case .english: "English"
        default: "\(rawValue.capitalized) script and language"
        }
    }

    /// Naming the language in the tool, such as `answer_in_telugu`, is what makes the model stick to it.
    /// A field named after the language does not work: Sarvam sometimes drops it from the reply.
    var tool: String { self == .spoken ? "answer" : "answer_in_\(rawValue)" }

    var instruction: String { "one or two sentences in \(name)" }

    /// Added to the routing prompt.
    var promptLine: String {
        self == .spoken ? "" : " The text of the \(tool) tool must always be in \(name), even when the user speaks another language. Never translate the arguments of other tools."
    }
}
