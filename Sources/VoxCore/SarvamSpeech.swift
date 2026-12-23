import Foundation

extension SarvamClient: SpeechToText {
    public func stream(_ audio: AsyncStream<Data>, keyterms: [String], onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
        var parts = URLComponents(string: "wss://api.sarvam.ai/speech-to-text-realtime/ws")!
        parts.queryItems = [
            .init(name: "model", value: "saaras:v4"),
            .init(name: "language_code", value: "auto"),
            .init(name: "stream_type", value: "fast"),
            .init(name: "mode", value: "translit"),
            .init(name: "endpointing", value: "manual"),
            .init(name: "encoding", value: "linear16"),
            .init(name: "sample_rate", value: "\(Transcriber.sampleRate)"),
            .init(name: "keyterms", value: JSON.array(keyterms.map { .string($0) }).text),
        ]
        // URLComponents leaves "+" alone, which servers read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: parts.url!)
        request.setValue(key, forHTTPHeaderField: "api-subscription-key")

        let socket = session.webSocketTask(with: request)
        socket.resume()
        return try await withTaskCancellationHandler {
            do {
                let transcript = try await socket.exchange { socket in
                    try await socket.send(.string(#"{"event":"speech_start"}"#))
                    try await audio.pieces(of: Transcriber.chunkBytes) { try await socket.send(.data($0)) }
                    try await socket.send(.string(#"{"event":"speech_end"}"#))
                } read: { message in
                    switch RealtimeEvent(message) {
                    case .partial(let text): onPartial(text)
                    case .final(let text): return text
                    case .error(let code): throw VoxError.realtime(code: code)
                    case nil: break
                    }
                    return nil
                }
                Task { await Self.close(socket) }
                return transcript
            } catch {
                socket.cancel()
                throw error
            }
        } onCancel: {
            socket.cancel()
        }
    }

    /// Ends the session politely so it is billed and closed correctly. Runs after the user has their result.
    private static func close(_ socket: URLSessionWebSocketTask) async {
        let timeout = Task {
            try await Task.sleep(for: .seconds(3))
            socket.cancel()
        }
        try? await socket.send(.string(#"{"event":"end"}"#))
        while let message = try? await socket.receive() {
            if case .string(let text) = message, text.contains("session.end") { break }
        }
        timeout.cancel()
        socket.cancel(with: .normalClosure, reason: nil)
    }

    public func upload(_ wav: Data, keyterms: [String]) async throws -> String {
        let form = speechForm([("model", "saaras:v4"), ("mode", "translit"), ("language_code", "unknown"), ("keyterms", JSON.array(keyterms.map { .string($0) }).text)], wav: wav)
        var request = request("speech-to-text", timeout: 10)
        request.httpMethod = "POST"
        request.setValue(form.type, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.body
        struct Reply: Decodable { let transcript: String }
        return try JSONDecoder().decode(Reply.self, from: await send(request)).transcript
    }
}

enum RealtimeEvent: Equatable {
    case partial(String), final(String), error(String)

    /// Nil for events Vox does not use, such as `session.begin`.
    init?(_ message: URLSessionWebSocketTask.Message) {
        guard case .string(let text) = message else { return nil }
        self.init(json: Data(text.utf8))
    }

    init?(json: Data) {
        struct Wire: Decodable { let event: String; let text: String?; let code: String?; let is_fatal: Bool? }
        guard let wire = try? JSONDecoder().decode(Wire.self, from: json) else { return nil }
        switch wire.event {
        case "transcript.partial": self = .partial(wire.text ?? "")
        case "transcript.final": self = .final(wire.text ?? "")
        case "error" where wire.is_fatal ?? true: self = .error(wire.code ?? "unknown")
        default: return nil
        }
    }
}
