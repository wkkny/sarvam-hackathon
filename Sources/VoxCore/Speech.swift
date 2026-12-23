import Foundation

/// Turns 16 kHz mono 16-bit PCM into a transcript, streaming while the user speaks.
public struct Transcriber: Sendable {
    public static let sampleRate = 16_000
    /// 40 ms of audio. Live text arrived about 60 ms sooner than with 100 ms chunks.
    static let chunkBytes = 1_280

    let client: SarvamClient
    let keyterms: [String]

    public init(client: SarvamClient, keyterms: [String]) {
        self.client = client
        self.keyterms = Array(keyterms.filter { $0.count <= 64 }.prefix(50))
    }

    /// Returns the final transcript once `audio` finishes. Uses the REST endpoint if streaming fails
    /// or gives no result within 3 seconds.
    public func transcribe(
        _ audio: AsyncStream<Data>,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let (relay, feed) = AsyncStream.makeStream(of: Data.self)
        let live = Task { try await stream(relay, onPartial: onPartial) }
        defer { live.cancel() }

        return try await withTaskCancellationHandler {
            var recording = Data()
            for await chunk in audio {
                recording.append(chunk)
                feed.yield(chunk)
            }
            feed.finish()
            try Task.checkCancellation()
            guard Loudness.hasSpeech(recording) else {
                NSLog("Vox: no speech in %.1f s of audio", Double(recording.count) / Double(Self.sampleRate * 2))
                throw VoxError.noSpeech
            }

            let deadline = Task {
                try await Task.sleep(for: .seconds(3))
                live.cancel()
            }
            defer { deadline.cancel() }

            var transcript: String
            do {
                transcript = try await live.value
            } catch {
                try Task.checkCancellation()
                if let error = error as? VoxError, error.isAccountProblem { throw error }
                transcript = try await upload(recording)
            }
            try Task.checkCancellation()
            transcript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard transcript.contains(where: \.isLetter) || transcript.contains(where: \.isNumber) else {
                throw VoxError.noSpeech
            }
            return transcript
        } onCancel: {
            live.cancel()
            feed.finish()
        }
    }

    // MARK: Realtime

    private func stream(_ audio: AsyncStream<Data>, onPartial: @escaping @Sendable (String) -> Void) async throws -> String {
        var parts = URLComponents(string: "wss://api.sarvam.ai/speech-to-text-realtime/ws")!
        parts.queryItems = [
            .init(name: "model", value: "saaras:v4"),
            .init(name: "language_code", value: "auto"),
            .init(name: "stream_type", value: "fast"),
            .init(name: "mode", value: "translit"),
            .init(name: "endpointing", value: "manual"),
            .init(name: "encoding", value: "linear16"),
            .init(name: "sample_rate", value: "\(Self.sampleRate)"),
            .init(name: "keyterms", value: try keytermsJSON()),
        ]
        // URLComponents leaves "+" alone, which servers read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: parts.url!)
        request.setValue(client.key, forHTTPHeaderField: "api-subscription-key")

        let socket = client.session.webSocketTask(with: request)
        socket.resume()

        return try await withTaskCancellationHandler {
            do {
                let transcript = try await exchange(socket, audio: audio, onPartial: onPartial)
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

    private func exchange(
        _ socket: URLSessionWebSocketTask,
        audio: AsyncStream<Data>,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        try await withThrowingTaskGroup(of: String?.self) { group in
            group.addTask {
                try await socket.send(.string(#"{"event":"speech_start"}"#))
                var pending = Data()
                for await chunk in audio {
                    pending.append(chunk)
                    while pending.count >= Self.chunkBytes {
                        try await socket.send(.data(Data(pending.prefix(Self.chunkBytes))))
                        pending = Data(pending.dropFirst(Self.chunkBytes))
                    }
                }
                if !pending.isEmpty { try await socket.send(.data(pending)) }
                try await socket.send(.string(#"{"event":"speech_end"}"#))
                return nil
            }
            group.addTask {
                while true {
                    guard let event = RealtimeEvent(try await socket.receive()) else { continue }
                    switch event {
                    case .partial(let text): onPartial(text)
                    case .final(let text): return text
                    case .error(let code): throw VoxError.realtime(code: code)
                    }
                }
            }
            for try await result in group {
                if let result {
                    group.cancelAll()
                    return result
                }
            }
            throw VoxError.invalidReply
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

    private func keytermsJSON() throws -> String {
        String(decoding: try JSONEncoder().encode(keyterms), as: UTF8.self)
    }

    // MARK: REST fallback

    func upload(_ pcm: Data) async throws -> String {
        let boundary = UUID().uuidString
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        field("model", "saaras:v4")
        field("mode", "translit")
        field("language_code", "unknown")
        field("keyterms", try keytermsJSON())
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
        body.append(Self.wav(pcm))
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = client.request("speech-to-text", timeout: 10)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        struct Reply: Decodable { let transcript: String }
        return try JSONDecoder().decode(Reply.self, from: await client.send(request)).transcript
    }

    static func wav(_ pcm: Data) -> Data {
        var data = Data()
        func add<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(Data("RIFF".utf8)); add(UInt32(36 + pcm.count)); data.append(Data("WAVEfmt ".utf8))
        add(UInt32(16)); add(UInt16(1)); add(UInt16(1))
        add(UInt32(sampleRate)); add(UInt32(sampleRate * 2)); add(UInt16(2)); add(UInt16(16))
        data.append(Data("data".utf8)); add(UInt32(pcm.count)); data.append(pcm)
        return data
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
