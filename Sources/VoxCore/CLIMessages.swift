import Foundation

/// What the `vox` command sends to the running app: one JSON line per connection, answered by one JSON line.
public struct CLIRequest: Codable, Sendable, Equatable {
    public static let version = 1
    /// Longer than anyone can say in the 30 seconds a recording lasts.
    public static let maxCommandLength = 500
    /// A question must fit on screen, so the user never answers one they cannot see all of.
    public static let maxQuestionLength = 500
    public static let maxMessageLength = 3_500
    public static let maxDetailsBytes = 50_000

    public enum Command: String, Codable, Sendable { case find, run, status, say, ask }

    public let version: Int
    public let id: String
    public let command: Command
    public let text: String?
    /// Longer Markdown text, shown when the user asks for more.
    public var details: String?
    /// Who is asking. Only a label: any program can use any name.
    public var from: String?
    /// The language `text` is written in, such as hi-IN.
    public var language: String?
    /// For `say`: reply only when it has been spoken.
    public var wait: Bool?
    /// For `find`: how many files to list.
    public var limit: Int?
    /// For `ask`: seconds until the question is taken back.
    public var timeout: Int?

    public init(_ command: Command, text: String? = nil) {
        version = Self.version
        id = UUID().uuidString
        self.command = command
        self.text = text
    }
}

public struct CLIReply: Codable, Sendable, Equatable {
    public var ok = true
    public var id: String?
    /// What Vox did, in English, such as "Opened Slack". For answers, the answer.
    public var message: String?
    /// web, site, app, file, find, answer, later or word.
    public var action: String?
    public var url: String?
    /// What the user said in reply to a question.
    public var transcript: String?
    /// The language of an answer, such as hi-IN.
    public var language: String?
    /// What `find` found.
    public var files: [FileMatch]?
    /// Each part, when one command asked for several things.
    public var results: [CLIReply]?
    public var status: Status?
    public var error: Failure?

    public struct Status: Codable, Sendable, Equatable {
        public enum Microphone: String, Codable, Sendable { case allowed, notAsked = "not_asked", blocked }
        public enum Activity: String, Codable, Sendable { case idle, listening, working }
        public let version: String
        /// Whether a Sarvam key is saved. The key itself never leaves the app.
        public let hasKey: Bool
        public let microphone: Microphone
        public let activity: Activity
        public let shortcut: String

        public init(version: String, hasKey: Bool, microphone: Microphone, activity: Activity, shortcut: String) {
            self.version = version
            self.hasKey = hasKey
            self.microphone = microphone
            self.activity = activity
            self.shortcut = shortcut
        }
    }

    public struct Failure: Codable, Sendable, Equatable {
        public let code: CLIErrorCode
        public let message: String
        /// The choices, when a command matched more than one thing.
        public var matches: [String]?
    }

    public init(message: String? = nil, action: String? = nil, url: String? = nil, language: String? = nil, status: Status? = nil) {
        self.message = message
        self.action = action
        self.url = url
        self.language = language
        self.status = status
    }

    public static func failure(_ code: CLIErrorCode, _ message: String, matches: [String]? = nil) -> CLIReply {
        var reply = CLIReply()
        reply.ok = false
        reply.error = .init(code: code, message: message, matches: matches)
        return reply
    }

    public static func failure(_ error: VoxError) -> CLIReply {
        switch error {
        case .badElevenLabsKey, .limitedElevenLabsKey: failure(.setup, error.message)
        case .badKey: failure(.setup, "Sarvam did not accept the API key. Check it in Vox's Settings")
        case .noCredits, .noElevenLabsCredits: failure(.noCredits, error.message)
        case .rateLimited: failure(.rateLimited, error.message)
        case .offline: failure(.offline, error.message)
        case .invalidReply: failure(.notUnderstood, error.message)
        case .elevenLabsDown, .server: failure(.service, error.message)
        case .noSpeech, .failed: failure(.failed, error.message)
        }
    }
}

public enum CLIErrorCode: String, Codable, Sendable, CaseIterable {
    case failed, usage, timeout, setup, offline, service, dismissed, busy
    case notRunning = "not_running", notAllowed = "not_allowed", notUnderstood = "not_understood", notFound = "not_found"
    case severalMatches = "several_matches", notAvailable = "not_available", noCredits = "no_credits", rateLimited = "rate_limited"

    public var exitCode: Int32 {
        switch self {
        case .usage: 2
        case .notRunning: 3
        case .timeout: 4
        case .dismissed: 5
        case .setup, .notAllowed: 6
        default: 1
        }
    }
}
