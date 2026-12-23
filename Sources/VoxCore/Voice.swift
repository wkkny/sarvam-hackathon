import Foundation

/// One Bulbul voice for each language it speaks.
public struct Voice: Sendable, Equatable {
    /// 16-bit mono samples, with no file header.
    public static let sampleRate = 24_000
    static let maxLength = 3_500

    public let language: String
    let speaker: String

    /// Nil if the language is unknown or Bulbul can't speak it. The text is then only shown.
    public init?(for text: String, language stated: String?) {
        guard let language = Self.language(of: text, stated: stated) else { return nil }
        self.language = language
        speaker = switch language {
        case "en-IN": "simran_en_conversation"
        case "bn-IN": "roopa_bn_conversational"
        case "gu-IN": "pooja_gu_conversational"
        case "kn-IN": "chaitra_kn_conversation"
        case "mr-IN": "ishita_mr_conversational"
        case "pa-IN": "anand_pa_conversation"
        case "ta-IN": "vijay_ta_narration"
        case "te-IN": "kavitha_te_conversation"
        // Malayalam and Odia have no voice of their own, and Sarvam says any v4 voice can speak them.
        default: "sanchita_hi_assistant"
        }
    }

    /// The script decides, because the model sometimes names the wrong language. Latin letters could be
    /// English or any Indian language written in English letters, so there the stated language counts.
    static func language(of text: String, stated: String?) -> String? {
        let scripts: [(ClosedRange<UInt32>, String)] = [
            (0x0900...0x097F, stated == "mr-IN" ? "mr-IN" : "hi-IN"), (0x0980...0x09FF, "bn-IN"), (0x0A00...0x0A7F, "pa-IN"), (0x0A80...0x0AFF, "gu-IN"),
            (0x0B00...0x0B7F, "od-IN"), (0x0B80...0x0BFF, "ta-IN"), (0x0C00...0x0C7F, "te-IN"), (0x0C80...0x0CFF, "kn-IN"), (0x0D00...0x0D7F, "ml-IN"),
        ]
        var counts: [String: Int] = [:]
        for letter in text.unicodeScalars {
            // The danda ends sentences in several scripts.
            guard ![0x0964, 0x0965].contains(letter.value), let language = scripts.first(where: { $0.0.contains(letter.value) })?.1 else { continue }
            counts[language, default: 0] += 1
        }
        if let most = counts.max(by: { $0.value < $1.value }) { return most.key }
        let supported = scripts.map(\.1) + ["en-IN", "mr-IN"]
        return stated.flatMap { supported.contains($0) ? $0 : nil }
    }
}

/// A company that turns text into speech.
public protocol TextToSpeech: Sendable {
    var session: URLSession { get }
    func speechRequest(_ text: String, voice: Voice) -> URLRequest
    func speechError(status: Int, body: Data) -> VoxError
}

extension TextToSpeech {
    /// Speech for `text`, as it is made. The first piece arrives long before the last.
    /// `backup` speaks instead if this one cannot start.
    public func speech(_ text: String, voice: Voice, backup: (any TextToSpeech)? = nil) -> AsyncThrowingStream<Data, any Error> {
        AsyncThrowingStream { feed in
            let task = Task {
                do {
                    let bytes: URLSession.AsyncBytes
                    do {
                        bytes = try await open(text, voice: voice)
                    } catch {
                        guard let backup, !Task.isCancelled else { throw error }
                        NSLog("Vox: using the backup voice: \(VoxError(error).message)")
                        bytes = try await backup.open(text, voice: voice)
                    }
                    // 50 ms at a time. Always whole samples, because a sample is two bytes.
                    let size = Voice.sampleRate / 20 * 2
                    var piece = Data(capacity: size)
                    for try await byte in bytes {
                        piece.append(byte)
                        if piece.count == size {
                            feed.yield(piece)
                            piece.removeAll(keepingCapacity: true)
                        }
                    }
                    if piece.count > 1 { feed.yield(piece.prefix(piece.count / 2 * 2)) }
                    feed.finish()
                } catch { feed.finish(throwing: error) }
            }
            feed.onTermination = { _ in task.cancel() }
        }
    }

    func open(_ text: String, voice: Voice) async throws -> URLSession.AsyncBytes {
        let (bytes, response) = try await session.bytes(for: speechRequest(String(text.prefix(Voice.maxLength)), voice: voice))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            var body = Data()
            for try await byte in bytes.prefix(4_000) { body.append(byte) }
            throw speechError(status: status, body: body)
        }
        return bytes
    }
}

extension SarvamClient: TextToSpeech {
    public func speechRequest(_ text: String, voice: Voice) -> URLRequest {
        var request = request("text-to-speech/stream", timeout: 10)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: JSON = [
            "text": .string(text), "language_code": .string(voice.language), "speaker": .string(voice.speaker),
            "model": "bulbul:v4-flash", "output_audio_codec": "linear16", "speech_sample_rate": .number(Double(Voice.sampleRate)),
        ]
        request.httpBody = body.data
        return request
    }

    public func speechError(status: Int, body: Data) -> VoxError { .status(status) }
}
