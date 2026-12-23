import AudioToolbox
import VoxCore

/// Plays speech while it is still arriving.
///
/// Uses an audio queue, not `AVAudioEngine`. Bluetooth earbuds leave call mode about two seconds after a recording,
/// usually while an answer is playing. The engine stops then and drops the sound it was given. A queue keeps it.
///
/// `@unchecked Sendable`: all mutable state is touched only on `queue`.
nonisolated final class Speaker: @unchecked Sendable {
    static let key = "speaksAnswers", agentKey = "speaksForAgents"

    private let queue = DispatchQueue(label: "vox.speaker", qos: .userInteractive)
    /// Separate, because starting the output waits for this one.
    private let callbacks = DispatchQueue(label: "vox.speaker.callbacks", qos: .userInteractive)
    private var output: Output?

    /// Loads the audio system ahead of time, so the first answer does not wait for it. Plays nothing.
    func prepare() {
        queue.async {
            guard let output = try? self.makeOutput() else { return }
            AudioQueuePrime(output.ref, 0, nil)
            AudioQueueDispose(output.ref, true)
        }
    }

    /// Returns when the last sound has played. Cancel the task to stop at once.
    func play(_ speech: AsyncThrowingStream<Data, any Error>, onStart: @MainActor @Sendable () -> Void) async throws {
        // Starts the output while the first sound is still on its way.
        let output = try await onQueue { try self.start() }
        defer { queue.async { self.stop(output) } }
        try await withTaskCancellationHandler {
            var isFirst = true
            for try await piece in speech {
                try Task.checkCancellation()
                try await onQueue { try self.add(piece, to: output) }
                if isFirst {
                    isFirst = false
                    await onStart()
                }
            }
            // Lets everything already added play to the end.
            try await onQueue { if self.output == output { AudioQueueStop(output.ref, false) } }
            while try await onQueue({ self.isRunning(output) }) { try await Task.sleep(for: .milliseconds(30)) }
        } onCancel: {
            queue.async { self.stop(output) }
        }
    }

    private struct Output: Equatable, @unchecked Sendable { let ref: AudioQueueRef }

    private func makeOutput() throws -> Output {
        var format = AudioStreamBasicDescription(
            mSampleRate: Double(Voice.sampleRate), mFormatID: kAudioFormatLinearPCM, mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0
        )
        var output: AudioQueueRef?
        try check(AudioQueueNewOutputWithDispatchQueue(&output, &format, 0, callbacks) { output, buffer in AudioQueueFreeBuffer(output, buffer) })
        guard let output else { throw VoxError.failed("No audio output") }
        return Output(ref: output)
    }

    private func start() throws -> Output {
        if let output { stop(output) }
        let output = try makeOutput()
        self.output = output
        // A moment of silence, because a queue with nothing in it does not start.
        try add(Data(count: Voice.sampleRate / 50 * 2), to: output)
        try check(AudioQueueStart(output.ref, nil))
        return output
    }

    private func add(_ samples: Data, to output: Output) throws {
        // Something newer is playing, or this was stopped.
        guard output == self.output else { throw CancellationError() }
        guard !samples.isEmpty else { return }
        var buffer: AudioQueueBufferRef?
        try check(AudioQueueAllocateBuffer(output.ref, UInt32(samples.count), &buffer))
        guard let buffer else { return }
        samples.withUnsafeBytes { buffer.pointee.mAudioData.copyMemory(from: $0.baseAddress!, byteCount: samples.count) }
        buffer.pointee.mAudioDataByteSize = UInt32(samples.count)
        try check(AudioQueueEnqueueBuffer(output.ref, buffer, 0, nil))
    }

    private func isRunning(_ output: Output) -> Bool {
        guard output == self.output else { return false }
        var isRunning: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioQueueGetProperty(output.ref, kAudioQueueProperty_IsRunning, &isRunning, &size) == noErr && isRunning != 0
    }

    /// Does nothing if something newer is already playing.
    private func stop(_ old: Output) {
        guard old == output else { return }
        output = nil
        AudioQueueDispose(old.ref, true)
    }

    private func check(_ status: OSStatus) throws {
        guard status == noErr else { throw VoxError.failed("Audio error \(status)") }
    }

    private func onQueue<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in queue.async { done.resume(with: Result(catching: work)) } }
    }
}
