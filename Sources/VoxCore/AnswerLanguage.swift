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
