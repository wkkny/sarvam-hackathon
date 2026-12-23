@preconcurrency import AVFoundation
import VoxCore

/// Records the microphone as 16 kHz mono 16-bit PCM, only between `start` and `stop`.
///
/// `@unchecked Sendable`: all mutable state is touched only on `queue`.
nonisolated final class Recorder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "vox.recorder", qos: .userInteractive)
    private var engine: AVAudioEngine?
    private var feed: AsyncStream<Data>.Continuation?
    private var observer: (any NSObjectProtocol)?

    /// Builds the audio setup ahead of time, so key down only has to start it. The microphone stays off.
    func prepare() {
        queue.async { if AVCaptureDevice.authorizationStatus(for: .audio) == .authorized { _ = self.readyEngine() } }
    }

    /// `onLevel` is called with the loudness of each buffer, starting with the first audio received.
    func start(onLevel: @escaping @Sendable (Double) -> Void, onFailure: @escaping @Sendable () -> Void) -> AsyncStream<Data> {
        let (stream, feed) = AsyncStream.makeStream(of: Data.self)
        queue.async {
            self.finish()
            self.feed = feed
            let engine = self.readyEngine()
            let input = engine.inputNode
            let source = input.outputFormat(forBus: 0)
            let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Double(Transcriber.sampleRate), channels: 1, interleaved: true)!
            guard source.sampleRate > 0, let converter = AVAudioConverter(from: source, to: target) else {
                self.finish()
                onFailure()
                return
            }
            input.installTap(onBus: 0, bufferSize: 512, format: source) { buffer, _ in
                guard let data = Self.convert(buffer, with: converter, to: target) else { return }
                feed.yield(data)
                onLevel(data.withUnsafeBytes { Loudness.level($0.bindMemory(to: Int16.self)) })
            }
            do {
                try engine.start()
            } catch {
                self.finish()
                self.engine = nil
                onFailure()
            }
        }
        return stream
    }

    func stop() {
        queue.async {
            self.finish()
            _ = self.readyEngine()
        }
    }

    private func finish() {
        guard feed != nil else { return }
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        feed?.finish()
        feed = nil
    }

    private func readyEngine() -> AVAudioEngine {
        if let engine {
            engine.prepare()
            return engine
        }
        let engine = AVAudioEngine()
        _ = engine.inputNode.outputFormat(forBus: 0)
        engine.prepare()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        // The input device changed, for example AirPods connected. Rebuild with its format next time.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            queue.async {
                self.finish()
                self.engine = nil
            }
        }
        self.engine = engine
        return engine
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat) -> Data? {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        nonisolated(unsafe) var supplied = false
        nonisolated(unsafe) let input = buffer
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            status.pointee = supplied ? .noDataNow : .haveData
            defer { supplied = true }
            return supplied ? nil : input
        }
        guard error == nil, output.frameLength > 0, let samples = output.int16ChannelData else { return nil }
        return Data(bytes: samples[0], count: Int(output.frameLength) * 2)
    }
}
