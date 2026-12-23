import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts
import VoxCore

/// What the user holds to talk: a combination such as ⌃⌥Space, or modifier keys on their own such as right ⌥.
enum TalkShortcut: Codable, Equatable {
    case combination(KeyboardShortcuts.Shortcut)
    /// A combination that also has fn, such as fn Space. `KeyboardShortcuts` leaves fn out.
    case fnCombination(KeyboardShortcuts.Shortcut)
    case modifiers(Set<ModifierKey>)

    static let standard = TalkShortcut.combination(.init(.space, modifiers: [.control, .option]))
    private static let key = "talkShortcut"

    static var saved: TalkShortcut {
        get { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? standard }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }

    /// One label per key, in the order macOS writes them.
    var keycaps: [String] {
        switch self {
        case .combination(let shortcut), .fnCombination(let shortcut):
            var modifiers = Self.symbols(shortcut.modifiers)
            if case .fnCombination = self { modifiers.insert("fn", at: 0) }
            let name = shortcut.description.drop { "⌃⌥⇧⌘".contains($0) }
            return modifiers + [name.isEmpty ? "?" : String(name).capitalized]
        case .modifiers(let keys):
            return ModifierKey.allCases.filter(keys.contains).map { key in
                key.label.hasPrefix("Right ") ? L("Right %@", String(key.label.dropFirst(6))) : key.label
            }
        }
    }

    var description: String { keycaps.joined(separator: " ") }

    var flags: NSEvent.ModifierFlags {
        switch self {
        case .combination(let shortcut): shortcut.modifiers
        case .fnCombination(let shortcut): shortcut.modifiers.union(.function)
        case .modifiers(let keys):
            keys.reduce(into: []) { flags, key in
                switch key {
                case .fn: flags.insert(.function)
                case .control, .rightControl: flags.insert(.control)
                case .option, .rightOption: flags.insert(.option)
                case .shift, .rightShift: flags.insert(.shift)
                case .command, .rightCommand: flags.insert(.command)
                }
            }
        }
    }

    static func symbols(_ flags: NSEvent.ModifierFlags) -> [String] {
        [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            .compactMap { (flag: NSEvent.ModifierFlags, symbol: String) in flags.contains(flag) ? symbol : nil }
    }
}

extension KeyboardShortcuts.Name {
    static let talk = Self("talk")
    /// `Esc` on its own, and `Esc` while the talk keys are still held. Both are active only while the pill is showing.
    static let cancel = Self("cancel", default: .init(.escape))
    static let cancelWhileHeld = Self("cancelWhileHeld")
}

/// Reports when the talk shortcut goes down and up, whichever kind it is.
final class TalkTrigger {
    var onDown: () -> Void = {}
    var onUp: () -> Void = {}
    /// Another key was pressed during a modifier-only hold, so the user is using a different shortcut.
    var onInterrupted: () -> Void = {}

    private(set) var shortcut = TalkShortcut.saved
    private var watcher: Task<Void, Never>?
    private var fnHotKey: FnHotKey?

    init() {
        KeyboardShortcuts.onKeyDown(for: .talk) { [weak self] in self?.onDown() }
        KeyboardShortcuts.onKeyUp(for: .talk) { [weak self] in self?.onUp() }
        resume()
    }

    func set(_ shortcut: TalkShortcut) {
        self.shortcut = shortcut
        TalkShortcut.saved = shortcut
        resume()
    }

    func pause() {
        watcher?.cancel()
        fnHotKey = nil
        KeyboardShortcuts.setShortcut(nil, for: .talk)
    }

    func resume() {
        pause()
        switch shortcut {
        case .combination(let combination): KeyboardShortcuts.setShortcut(combination, for: .talk)
        case .fnCombination(let combination):
            fnHotKey = FnHotKey(combination, onDown: { [weak self] in self?.onDown() }, onUp: { [weak self] in self?.onUp() })
        case .modifiers(let keys): watch(keys)
        }
    }

    /// False once any modifier in a combination is released. macOS can miss the key-up in that case.
    var modifiersHeld: Bool {
        if case .modifiers = shortcut { return true }
        return NSEvent.modifierFlags.isSuperset(of: shortcut.flags)
    }

    /// macOS cannot register modifiers alone as a shortcut, and event monitors need the Accessibility permission.
    /// Reading the current key state needs neither.
    private func watch(_ keys: Set<ModifierKey>) {
        watcher = Task { [weak self] in
            var detector = HoldDetector(keys)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(25), tolerance: .milliseconds(5))
                guard !Task.isCancelled, let self else { return }
                switch detector.update(pressed: Self.pressed, presses: Self.presses, time: ProcessInfo.processInfo.systemUptime) {
                case .down: onDown()
                case .up: onUp()
                case .interrupted: onInterrupted()
                case nil: break
                }
            }
        }
    }

    private static var pressed: Set<ModifierKey> {
        Set(ModifierKey.allCases.filter { CGEventSource.keyState(.combinedSessionState, key: $0.keyCode) })
    }

    private static var presses: UInt32 {
        [CGEventType.keyDown, .leftMouseDown, .rightMouseDown].reduce(0) {
            $0 &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: $1)
        }
    }
}

/// Registers a combination that includes fn. macOS then keeps the key from other apps, as with any shortcut.
private final class FnHotKey {
    static let mask = UInt32(kEventKeyModifierFnMask)
    private static let signature: OSType = 0x566F_7846
    private static weak var current: FnHotKey?
    private static var handler: EventHandlerRef?

    private let onDown: () -> Void, onUp: () -> Void
    private var hotKey: EventHotKeyRef?

    init(_ shortcut: KeyboardShortcuts.Shortcut, onDown: @escaping () -> Void, onUp: @escaping () -> Void) {
        (self.onDown, self.onUp) = (onDown, onUp)
        Self.installHandler()
        Self.current = self
        RegisterEventHotKey(UInt32(shortcut.carbonKeyCode), UInt32(shortcut.carbonModifiers) | Self.mask,
                            EventHotKeyID(signature: Self.signature, id: 1), GetEventDispatcherTarget(), 0, &hotKey)
    }

    isolated deinit { if let hotKey { UnregisterEventHotKey(hotKey) } }

    private static func installHandler() {
        guard handler == nil else { return }
        let types = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let isDown = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            // Hot key events arrive on the main thread.
            return MainActor.assumeIsolated {
                guard id.signature == FnHotKey.signature, let current = FnHotKey.current else { return OSStatus(eventNotHandledErr) }
                isDown ? current.onDown() : current.onUp()
                return noErr
            }
        }, types.count, types, nil, &handler)
    }
}

enum CancelShortcut {
    static func setEnabled(_ enabled: Bool, whileHolding shortcut: TalkShortcut) {
        guard enabled else { return KeyboardShortcuts.disable(.cancel, .cancelWhileHeld) }
        let held = shortcut.flags.intersection([.control, .option, .shift, .command])
        KeyboardShortcuts.setShortcut(held.isEmpty ? nil : .init(.escape, modifiers: held), for: .cancelWhileHeld)
        KeyboardShortcuts.enable(.cancel, .cancelWhileHeld)
    }
}
