import Foundation

/// A company that turns speech into text.
public protocol SpeechToText: Sendable {
    /// Sends the audio as it arrives, and returns the final transcript soon after it ends.
    func stream(_ audio: AsyncStream<Data>, keyterms: [String], onPartial: @escaping @Sendable (String) -> Void) async throws -> String
    /// Sends a whole recording, for when streaming fails.
    func upload(_ wav: Data, keyterms: [String]) async throws -> String
}

/// Turns 16 kHz mono 16-bit PCM into a transcript, streaming while the user speaks.
public struct Transcriber: Sendable {
    public static let sampleRate = 16_000
    /// 40 ms of audio. Live text arrived about 60 ms sooner than with 100 ms chunks.
    static let chunkBytes = 1_280

    let service: any SpeechToText
    let keyterms: [String]

    public init(service: any SpeechToText, keyterms: [String]) {
        self.service = service
        self.keyterms = Array(keyterms.filter { $0.count <= 64 }.prefix(50))
    }

    /// Returns the final transcript once `audio` finishes. Uses the REST endpoint if streaming fails
    /// or gives no result within 3 seconds.
    public func transcribe(
        _ audio: AsyncStream<Data>,
        onPartial: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let (relay, feed) = AsyncStream.makeStream(of: Data.self)
        let live = Task { try await service.stream(relay, keyterms: keyterms, onPartial: onPartial) }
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
                transcript = try await service.upload(Self.wav(recording), keyterms: keyterms)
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

extension URLSessionWebSocketTask {
    /// Sends audio and reads replies side by side, until a reply gives a result.
    func exchange(send: @escaping @Sendable (URLSessionWebSocketTask) async throws -> Void, read: @escaping @Sendable (Message) throws -> String?) async throws -> String {
        try await withThrowingTaskGroup(of: String?.self) { group in
            group.addTask {
                try await send(self)
                return nil
            }
            group.addTask {
                while true {
                    if let result = try read(try await self.receive()) { return result }
                }
            }
            do {
                for try await result in group {
                    if let result {
                        group.cancelAll()
                        return result
                    }
                }
                throw VoxError.invalidReply
            } catch {
                // Sending can wait forever on a connection the server has refused, and the group waits for it.
                cancel()
                throw error
            }
        }
    }
}

extension AsyncStream<Data> {
    /// The same bytes in pieces of one size. Only the last can be shorter.
    func pieces(of size: Int, _ body: (Data) async throws -> Void) async throws {
        var pending = Data()
        for await chunk in self {
            pending.append(chunk)
            while pending.count >= size {
                try await body(Data(pending.prefix(size)))
                pending = Data(pending.dropFirst(size))
            }
        }
        if !pending.isEmpty { try await body(pending) }
    }
}

/// The body of a form with a recording in it.
func speechForm(_ fields: [(String, String)], wav: Data) -> (body: Data, type: String) {
    let boundary = UUID().uuidString
    var body = Data()
    for (name, value) in fields {
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
    }
    body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
    body.append(wav)
    body.append(Data("\r\n--\(boundary)--\r\n".utf8))
    return (body, "multipart/form-data; boundary=\(boundary)")
}
