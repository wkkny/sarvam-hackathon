import AudioToolbox
import CoreAudio
import Foundation

/// Silences the Mac while the user dictates, and puts the sound back after.
/// On its own queue, in order, because a Bluetooth device can be slow to reply.
nonisolated enum SystemSound {
    static let key = "mutesWhileDictating"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    /// What Vox silenced. Saved, so the sound comes back even if Vox quits unexpectedly.
    private static let savedKey = "silencedOutput"
    private static let queue = DispatchQueue(label: "vox.system-sound", qos: .userInteractive)

    static func silence() { queue.async { mute() } }
    static func restore() { queue.async { unmute() } }
    /// For quitting, which would not wait for the queue.
    static func restoreNow() { queue.sync { unmute() } }

    private static func mute() {
        // Still silent from last time.
        guard UserDefaults.standard.dictionary(forKey: savedKey) == nil else { return }
        guard let device: AudioDeviceID = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, 0),
              let uid = uid(of: device) else { return }
        if canSet(device, kAudioDevicePropertyMute), let muted: UInt32 = read(device, kAudioDevicePropertyMute, output, 0) {
            // If the user muted it, it stays that way after.
            guard muted == 0 else { return }
            UserDefaults.standard.set(["uid": uid], forKey: savedKey)
            if write(device, kAudioDevicePropertyMute, UInt32(1)) { return }
        }
        // Some outputs have a volume but no mute.
        if canSet(device, volume), let level: Float32 = read(device, volume, output, 0), level > 0 {
            UserDefaults.standard.set(["uid": uid, "volume": Double(level)], forKey: savedKey)
            if write(device, volume, Float32(0)) { return }
        }
        UserDefaults.standard.removeObject(forKey: savedKey)
    }

    private static func unmute() {
        guard let saved = UserDefaults.standard.dictionary(forKey: savedKey), let uid = saved["uid"] as? String else { return }
        UserDefaults.standard.removeObject(forKey: savedKey)
        // Not found if it was unplugged.
        guard let device = device(uid) else { return }
        guard let level = saved["volume"] as? Double else { _ = write(device, kAudioDevicePropertyMute, UInt32(0)); return }
        // Unless the user has turned it up since.
        if let now: Float32 = read(device, volume, output, 0), now == 0 { _ = write(device, volume, Float32(level)) }
    }

    // MARK: Core Audio

    private static let output = kAudioDevicePropertyScopeOutput
    private static let volume = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    private static func address(_ property: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        .init(mSelector: property, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<Value: BitwiseCopyable>(_ object: AudioObjectID, _ property: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ empty: Value) -> Value? {
        var address = address(property, scope), value = empty, size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func write<Value: BitwiseCopyable>(_ device: AudioDeviceID, _ property: AudioObjectPropertySelector, _ value: Value) -> Bool {
        var address = address(property, output), value = value
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value) == noErr
    }

    private static func canSet(_ device: AudioDeviceID, _ property: AudioObjectPropertySelector) -> Bool {
        var address = address(property, output), canSet = DarwinBoolean(false)
        return AudioObjectHasProperty(device, &address) && AudioObjectIsPropertySettable(device, &address, &canSet) == noErr && canSet.boolValue
    }

    private static func uid(of device: AudioDeviceID) -> String? {
        var address = address(kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal), size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size), uid: Unmanaged<CFString>?
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr ? uid?.takeRetainedValue() as String? : nil
    }

    private static func device(_ uid: String) -> AudioDeviceID? {
        var address = address(kAudioHardwarePropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal), name = uid as CFString
        var device = AudioDeviceID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafePointer(to: &name) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }
}
