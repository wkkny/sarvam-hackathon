import Foundation

/// Speech to text and text to speech from ElevenLabs, which the user can pick instead of Sarvam's.
/// Sarvam still works out commands and answers.
public struct ElevenLabsClient: Sendable {
    static let base = URL(string: "https://api.elevenlabs.io")!
    /// Speaks all of Vox's languages, including Odia, which the other fast models do not.
    static let voiceModel = "eleven_v4_turbo"
    /// Sarah, one of the voices every account has.
    public static let standardVoice = "EXAVITQu4vr4xnSDxMaL"

    let key: String
    public var voiceID: String
    public let session: URLSession

    public init(key: String, voiceID: String = standardVoice) {
        self.key = key
        self.voiceID = voiceID
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        session = URLSession(configuration: config)
    }

    public struct NamedVoice: Decodable, Sendable, Hashable {
        public let voice_id: String, name: String
    }

    /// The voices in the user's account. Fails if the key may not read them, which speech does not need.
    public func voices() async throws -> [NamedVoice] {
        struct Reply: Decodable { let voices: [NamedVoice] }
        return try JSONDecoder().decode(Reply.self, from: await send(request("v2/voices", [.init(name: "page_size", value: "100")]))).voices
    }

    /// Tries both services, because a key can be limited to some of them. Costs one or two characters.
    public func validateKey() async throws {
        async let speaks = open("ok", voice: Voice(for: "ok", language: "en-IN")!)
        let (silence, feed) = AsyncStream.makeStream(of: Data.self)
        feed.yield(Data(count: Transcriber.sampleRate))
        feed.finish()
        _ = try await stream(silence, keyterms: []) { _ in }
        _ = try await speaks
    }

    /// Opens the HTTPS connection early, for the voice.
    public func warmUp() async {
        _ = try? await session.data(for: request("v1/models", timeout: 3))
    }

    private func request(_ path: String, _ query: [URLQueryItem] = [], timeout: TimeInterval = 10) -> URLRequest {
        var request = URLRequest(url: Self.base.appending(path: path).appending(queryItems: query), timeoutInterval: timeout)
        request.setValue(key, forHTTPHeaderField: "xi-api-key")
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw speechError(status: status, body: data) }
        return data
    }
}

extension ElevenLabsClient: SpeechToText {
    public func stream(_ audio: AsyncStream<Data>, keyterms: [String], onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
        var parts = URLComponents(string: "wss://api.elevenlabs.io/v1/speech-to-text/realtime")!
        parts.queryItems = [
            .init(name: "model_id", value: "scribe_v3_live"),
            .init(name: "audio_format", value: "pcm_\(Transcriber.sampleRate)"),
            .init(name: "commit_strategy", value: "manual"),
            // People mix English with their own language in one sentence.
            .init(name: "multilang_mode", value: "true"),
        ] + Self.allowed(keyterms).map { .init(name: "keyterms", value: $0) }
        // URLComponents leaves "+" alone, which servers read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: parts.url!)
        request.setValue(key, forHTTPHeaderField: "xi-api-key")

        let socket = session.webSocketTask(with: request)
        socket.resume()
        return try await withTaskCancellationHandler {
            defer { socket.cancel(with: .normalClosure, reason: nil) }
            return try await socket.exchange { socket in
                try await audio.pieces(of: Transcriber.chunkBytes) { try await socket.send(.string(Self.chunk($0))) }
                try await socket.send(.string(Self.chunk(Data(), isLast: true)))
            } read: { message in
                guard case .string(let text) = message else { return nil }
                switch try ElevenLabsEvent(json: Data(text.utf8)) {
                case .partial(let text): onPartial(text)
                case .final(let text): return text
                case nil: break
                }
                return nil
            }
        } onCancel: {
            socket.cancel()
        }
    }

    public func upload(_ wav: Data, keyterms: [String]) async throws -> String {
        let form = speechForm([("model_id", "scribe_v3")] + Self.allowed(keyterms).map { ("keyterms", $0) }, wav: wav)
        var request = request("v1/speech-to-text")
        request.httpMethod = "POST"
        request.setValue(form.type, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.body
        struct Reply: Decodable { let text: String }
        return try JSONDecoder().decode(Reply.self, from: await send(request)).text
    }

    private static func chunk(_ audio: Data, isLast: Bool = false) -> String {
        (["message_type": "input_audio_chunk", "audio_base_64": .string(audio.base64EncodedString()), "sample_rate": .number(Double(Transcriber.sampleRate)), "commit": .bool(isLast)] as JSON).text
    }

    /// ElevenLabs takes 100 terms, 1,000 characters in all, and 50 in one term.
    static func allowed(_ keyterms: [String]) -> [String] {
        var room = 1_000, places = 100
        return keyterms.filter { term in
            guard term.count <= 50, term.count <= room, places > 0 else { return false }
            room -= term.count
            places -= 1
            return true
        }
    }
}

enum ElevenLabsEvent: Equatable {
    case partial(String), final(String)

    /// Nil for events Vox does not use, such as `session_started`.
    init?(json: Data) throws {
        struct Wire: Decodable { let message_type: String; let text: String?; let error: String? }
        guard let wire = try? JSONDecoder().decode(Wire.self, from: json) else { return nil }
        switch wire.message_type {
        case "partial_transcript": self = .partial(wire.text ?? "")
        case "committed_transcript": self = .final(wire.text ?? "")
        case "auth_error": throw wire.error?.contains("permission") == true ? VoxError.limitedElevenLabsKey : .badElevenLabsKey
        case "quota_exceeded": throw VoxError.noElevenLabsCredits
        case "rate_limited": throw VoxError.rateLimited
        case _ where wire.error != nil: throw VoxError.elevenLabsDown
        default: return nil
        }
    }
}

extension ElevenLabsClient: TextToSpeech {
    public func speechRequest(_ text: String, voice: Voice) -> URLRequest {
        var request = request("v1/text-to-speech/\(voiceID)/stream", [.init(name: "output_format", value: "pcm_\(Voice.sampleRate)")])
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // "hi-IN" is "hi" here, and Odia is "or" rather than "od".
        let language = voice.language == "od-IN" ? "or" : String(voice.language.prefix(2))
        let body: JSON = ["text": .string(text), "model_id": .string(Self.voiceModel), "language_code": .string(language)]
        request.httpBody = body.data
        return request
    }

    /// ElevenLabs uses 401 for several problems, and 400 for a key of the wrong length.
    public func speechError(status: Int, body: Data) -> VoxError {
        struct Reply: Decodable {
            struct Detail: Decodable { let status: String? }
            let detail: Detail
        }
        let reason = (try? JSONDecoder().decode(Reply.self, from: body))?.detail.status ?? ""
        return switch reason {
        case "missing_permissions": .limitedElevenLabsKey
        case "quota_exceeded": .noElevenLabsCredits
        case _ where reason.hasPrefix("invalid_api_key"): .badElevenLabsKey
        default: switch status {
            case 401: .badElevenLabsKey
            case 402: .noElevenLabsCredits
            case 429: .rateLimited
            default: .elevenLabsDown
            }
        }
    }
}
