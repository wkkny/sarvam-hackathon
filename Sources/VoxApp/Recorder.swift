@preconcurrency import AVFoundation
import CoreAudio
import IOKit
import Observation
import VoxCore

/// Records the microphone as 16 kHz mono 16-bit PCM, only between `start` and `stop`.
///
/// Uses a capture session, not `AVAudioEngine`. The engine ties the microphone to the speakers, so it stopped itself
/// about 0.1 s into every recording with Bluetooth earbuds, which change their output when their microphone starts.
///
/// `@unchecked Sendable`: all mutable state is touched only on `queue`, which also receives the audio.
nonisolated final class Recorder: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "vox.recorder", qos: .userInteractive)
    private var session: AVCaptureSession?
    private var deviceID: String?
    private var recording: Recording?
    private var observers: [any NSObjectProtocol] = []

    /// It can outlast a session, because losing the device needs a new one.
    private struct Recording {
        let feed: AsyncStream<Data>.Continuation
        let onLevel: @Sendable (Double) -> Void
        let onFailure: @Sendable () -> Void
        var restartsLeft = 3
    }

    /// Builds the audio setup ahead of time, so key down only has to start it. The microphone stays off.
    func prepare() {
        queue.async { if AVCaptureDevice.authorizationStatus(for: .audio) == .authorized { _ = self.readySession() } }
    }

    /// `onLevel` is called with the loudness of each buffer, starting with the first audio received.
    func start(onLevel: @escaping @Sendable (Double) -> Void, onFailure: @escaping @Sendable () -> Void) -> AsyncStream<Data> {
        let (stream, feed) = AsyncStream.makeStream(of: Data.self)
        queue.async {
            self.finish()
            self.recording = Recording(feed: feed, onLevel: onLevel, onFailure: onFailure)
            self.run()
        }
        return stream
    }

    func stop() {
        queue.async { self.finish() }
    }

    private func run() {
        guard let session = readySession() else { return fail() }
        session.startRunning()
        if !session.isRunning { fail() }
    }

    private func fail() {
        let onFailure = recording?.onFailure
        finish()
        session = nil
        onFailure?()
    }

    private func finish() {
        guard let recording else { return }
        self.recording = nil
        recording.feed.finish()
        session?.stopRunning()
    }

    /// The microphone chosen in System Settings can change between recordings.
    private func readySession() -> AVCaptureSession? {
        guard let device = Self.microphone() else { return nil }
        if let session, device.uniqueID == deviceID { return session }
        let session = AVCaptureSession(), output = AVCaptureAudioDataOutput()
        guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input), session.canAddOutput(output) else { return nil }
        session.addInput(input)
        session.addOutput(output)
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Transcriber.sampleRate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]
        output.setSampleBufferDelegate(self, queue: queue)

        observers.forEach(NotificationCenter.default.removeObserver)
        observers = [
            (AVCaptureSession.runtimeErrorNotification, session as AnyObject),
            (AVCaptureDevice.wasDisconnectedNotification, device as AnyObject),
        ].map { name, object in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { [weak self, weak session] _ in
                guard let self, let session else { return }
                queue.async { if session === self.session { self.replaceSession() } }
            }
        }
        self.session = session
        deviceID = device.uniqueID
        return session
    }

    /// The one picked in Settings. If that is Auto, or it is not connected, the Mac's choice, but not Bluetooth earbuds.
    ///
    /// Earbuds switch to call mode while their microphone is on, and back about two seconds later, in the middle of
    /// an answer. Their sound changes both times. With the Mac's microphone they never switch.
    private static func microphone() -> AVCaptureDevice? {
        if let id = UserDefaults.standard.string(forKey: Microphone.key), !id.isEmpty, let picked = AVCaptureDevice(uniqueID: id), picked.isConnected { return picked }
        let chosen = AVCaptureDevice.default(for: .audio)
        guard let chosen, [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(UInt32(bitPattern: chosen.transportType)),
              !isLidClosed else { return chosen }
        return Microphone.devices.first { UInt32(bitPattern: $0.transportType) == kAudioDeviceTransportTypeBuiltIn } ?? chosen
    }

    /// A closed lid turns off the Mac's microphone.
    private static var isLidClosed: Bool {
        let power = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(power) }
        return IORegistryEntryCreateCFProperty(power, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool ?? false
    }

    /// Carries on with whatever microphone is now the default, such as when earbuds go back in their case.
    private func replaceSession() {
        session?.stopRunning()
        session = nil
        guard let left = recording?.restartsLeft else { return }
        guard left > 0 else { return fail() }
        recording?.restartsLeft -= 1
        run()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let recording, let data = try? buffer.dataBuffer?.dataBytes(), !data.isEmpty else { return }
        recording.feed.yield(data)
        recording.onLevel(data.withUnsafeBytes { Loudness.level($0.bindMemory(to: Int16.self)) })
    }
}

/// The microphones to pick from in Settings.
@Observable
final class Microphone {
    static let shared = Microphone()
    /// The picked one's ID. Empty means Auto. The name is kept to show while it is not connected.
    nonisolated static let key = "microphone", nameKey = "microphoneName"

    private(set) var connected = Microphone.list
    var picked = UserDefaults.standard.string(forKey: key) ?? "" {
        didSet {
            UserDefaults.standard.set(picked, forKey: Self.key)
            UserDefaults.standard.set(connected.first { $0.id == picked }?.name, forKey: Self.nameKey)
        }
    }

    var options: [(String, String)] {
        var options = [("", L("Auto"))] + connected.map { ($0.id, $0.name) }
        if !options.contains(where: { $0.0 == picked }) {
            options.append((picked, L("%@ (not connected)", UserDefaults.standard.string(forKey: Self.nameKey) ?? L("Microphone"))))
        }
        return options
    }

    private static var list: [(id: String, name: String)] { devices.map { ($0.uniqueID, $0.localizedName) } }
    private func reload() { connected = Self.list }

    /// Keeps the list up to date while Settings is open.
    func watch() async {
        reload()
        await withTaskGroup(of: Void.self) { group in
            for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
                group.addTask { for await _ in NotificationCenter.default.notifications(named: name).map({ _ in () }) { await self.reload() } }
            }
        }
    }

    nonisolated static var devices: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices
    }
}
