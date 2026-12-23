import Foundation

public enum VoxError: Error, Equatable, Sendable {
    case badKey, noCredits, rateLimited, offline, noSpeech, invalidReply
    case badElevenLabsKey, noElevenLabsCredits, elevenLabsDown
    /// The key works, but may not use speech to text or text to speech.
    case limitedElevenLabsKey
    case server(Int)
    case failed(String)

    public var message: String {
        switch self {
        case .badKey: "Check your Sarvam API key in Settings"
        case .noCredits: "Your Sarvam credits have run out"
        case .rateLimited: "Too many requests. Try again in a moment"
        case .offline: "You're offline"
        case .noSpeech: "Didn't catch that"
        case .invalidReply: "Not sure what to do with that"
        case .badElevenLabsKey: "Check your ElevenLabs API key in Settings"
        case .noElevenLabsCredits: "Your ElevenLabs credits have run out"
        case .limitedElevenLabsKey: "Your ElevenLabs key needs access to Speech to Text and Text to Speech"
        case .elevenLabsDown: "ElevenLabs isn't responding"
        case .server: "Sarvam isn't responding"
        case .failed(let text): text
        }
    }

    /// Retrying over another endpoint cannot fix these.
    var isAccountProblem: Bool { isKeyProblem || self == .noCredits || self == .noElevenLabsCredits }
    public var isKeyProblem: Bool { [.badKey, .badElevenLabsKey, .limitedElevenLabsKey].contains(self) }

    static func status(_ code: Int) -> VoxError {
        switch code {
        case 401, 403: .badKey
        case 402: .noCredits
        case 429: .rateLimited
        default: .server(code)
        }
    }

    static func realtime(code: String) -> VoxError {
        switch code {
        case "invalid_subscription_key", "invalid_api_key_error": .badKey
        case "insufficient_quota_error": .noCredits
        case "rate_limit_exceeded_error": .rateLimited
        default: .failed("Speech failed (\(code))")
        }
    }

    public init(_ error: any Error) {
        switch error {
        case let error as VoxError: self = error
        case let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost].contains(error.code):
            self = .offline
        case is URLError: self = .server(0)
        default: self = .failed("Something went wrong")
        }
    }
}
