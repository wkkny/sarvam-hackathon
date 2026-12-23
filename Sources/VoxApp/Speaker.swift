@preconcurrency import AVFoundation
import VoxCore

/// Plays speech while it is still arriving.
///
/// `@unchecked Sendable`: all mutable state is touched only on `queue`.
nonisolated final class Speaker: @unchecked Sendable {
    static let key = "speaksAnswers", agentKey = "speaksForAgents"

    private let queue = DispatchQueue(label: "vox.speaker", qos: .userInteractive)
    private let format = AVAudioFormat(standardFormatWithSampleRate: Double(Voice.sampleRate), channels: 1)!
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var observer: (any NSObjectProtocol)?

    /// Loads the audio system ahead of time, so the first answer does not wait for it. Plays nothing.
    func prepare() {
        queue.async {
            let engine = AVAudioEngine()
            _ = engine.mainMixerNode
            engine.prepare()
        }
    }

    /// Returns when the last sound has played. Cancel the task to stop at once.
    func play(_ speech: AsyncThrowingStream<Data, any Error>, onStart: @MainActor @Sendable () -> Void) async throws {
        // Starts the output while the first sound is still on its way.
        let player = try await onQueue { try self.start() }
        defer { queue.async { self.stop(player) } }
        try await withTaskCancellationHandler {
            var isFirst = true
            var last: AVAudioPCMBuffer?
            // One piece behind, so the end of the last one can be waited for.
            for try await piece in speech {
                try Task.checkCancellation()
                guard let buffer = buffer(piece) else { continue }
                if let last { schedule(last, on: player) }
                last = buffer
                if isFirst {
                    isFirst = false
                    await onStart()
                }
            }
            try Task.checkCancellation()
            if let last { await player.scheduleBuffer(last, completionCallbackType: .dataPlayedBack) }
            try Task.checkCancellation()
        } onCancel: {
            queue.async { self.stop(player) }
        }
    }

    private func schedule(_ buffer: AVAudioPCMBuffer, on player: AVAudioPlayerNode) { player.scheduleBuffer(buffer, completionHandler: nil) }

    private func start() throws -> AVAudioPlayerNode {
        stop(player)
        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try engine.start()
        player.play()
        // The output changed, for example AirPods connected. Carry on through the new one.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            queue.async {
                guard self.player === player else { return }
                if (try? engine.start()) == nil { self.stop(player) } else { player.play() }
            }
        }
        self.engine = engine
        self.player = player
        return player
    }

    /// Does nothing if something newer is already playing.
    private func stop(_ old: AVAudioPlayerNode?) {
        guard let old, old === player else { return }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        old.stop()
        engine?.stop()
        engine = nil
        player = nil
    }

    private func onQueue<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in queue.async { done.resume(with: Result(catching: work)) } }
    }

    private func buffer(_ samples: Data) -> AVAudioPCMBuffer? {
        let count = samples.count / 2
        guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)), let output = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        samples.withUnsafeBytes { bytes in
            for index in 0..<count { output[index] = Float(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: index * 2, as: Int16.self))) / 32768 }
        }
        return buffer
    }
}
