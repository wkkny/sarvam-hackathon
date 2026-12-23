import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts
import VoxCore

/// What holding a shortcut is for. Each purpose has its own, and both work at the same time.
enum HoldPurpose: CaseIterable {
    case command, dictation

    var standard: TalkShortcut {
        switch self {
        case .command: .modifiers([.fn])
        case .dictation: .modifiers([.rightOption])
        }
    }

    var other: HoldPurpose { self == .command ? .dictation : .command }
    fileprivate var key: String { self == .command ? "talkShortcut" : "dictationShortcut" }
    fileprivate var name: KeyboardShortcuts.Name { self == .command ? .talk : .dictate }
}

/// What the user holds to talk: a combination such as ⌃⌥Space, or modifier keys on their own such as right ⌥.
enum TalkShortcut: Codable, Equatable {
    case combination(KeyboardShortcuts.Shortcut)
    /// A combination that also has fn, such as fn Space. `KeyboardShortcuts` leaves fn out.
    case fnCombination(KeyboardShortcuts.Shortcut)
    case modifiers(Set<ModifierKey>)

    /// The default until Dec 2026.
    private static let earlierStandard = TalkShortcut.combination(.init(.space, modifiers: [.control, .option]))

    /// Saves the default talk shortcut the first time. Someone who used the earlier default without choosing it keeps it.
    static func settleDefault(hasUsedVox: () -> Bool) {
        guard UserDefaults.standard.data(forKey: HoldPurpose.command.key) == nil else { return }
        (hasUsedVox() ? earlierStandard : HoldPurpose.command.standard).save(for: .command)
    }

    /// The user's choice, kept while dictation is off.
    static func saved(for purpose: HoldPurpose) -> TalkShortcut {
        UserDefaults.standard.data(forKey: purpose.key).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? purpose.standard
    }

    func save(for purpose: HoldPurpose) { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: purpose.key) }

    func clashes(with other: TalkShortcut) -> Bool { physicalKeys.clashes(with: other.physicalKeys) }

    private var physicalKeys: ShortcutKeys {
        switch self {
        case .modifiers(let keys): .init(keys)
        case .combination(let shortcut), .fnCombination(let shortcut):
            .init(Set([(.function, .fn), (.control, .control), (.option, .option), (.shift, .shift), (.command, .command)]
                .compactMap { (flag: NSEvent.ModifierFlags, key: ModifierKey) in flags.contains(flag) ? key : nil }), key: shortcut.carbonKeyCode)
        }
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
    static let dictate = Self("dictate")
    /// `Esc` on its own, and `Esc` while the talk keys are still held. Both are active only while the pill is showing.
    static let cancel = Self("cancel", default: .init(.escape))
    static let cancelWhileHeld = Self("cancelWhileHeld")
}

/// What macOS does with the fn (🌐) key by itself, such as opening emoji.
enum FnKey {
    /// Unset means macOS's own default, which does something on every Mac with a 🌐 key.
    static var isUsedByMacOS: Bool {
        let domain = "com.apple.HIToolbox" as CFString
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue("AppleFnUsageType" as CFString, domain) as? Int != 0
    }

    static func openSettings() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!) }
}

/// Reports when the talk and dictation shortcuts go down and up, whichever kind they are.
final class TalkTrigger {
    var onDown: (HoldPurpose) -> Void = { _ in }
    var onUp: (HoldPurpose) -> Void = { _ in }
    /// Another key was pressed during a modifier-only hold, so the user is using a different shortcut or typing a symbol.
    var onInterrupted: (HoldPurpose) -> Void = { _ in }

    private static let dictatesKey = "dictates"
    /// The shortcuts in use. There is none for dictation while it is off.
    private var shortcuts: [HoldPurpose: TalkShortcut]
    private var watcher: Task<Void, Never>?
    private var fnHotKeys: [FnHotKey] = []

    init(hasUsedVox: () -> Bool = { false }) {
        TalkShortcut.settleDefault(hasUsedVox: hasUsedVox)
        let talk = TalkShortcut.saved(for: .command), dictate = TalkShortcut.saved(for: .dictation)
        // Decided once, so changing the talk shortcut later does not turn dictation on by itself.
        if UserDefaults.standard.object(forKey: Self.dictatesKey) == nil { UserDefaults.standard.set(!talk.clashes(with: dictate), forKey: Self.dictatesKey) }
        shortcuts = [.command: talk]
        if UserDefaults.standard.bool(forKey: Self.dictatesKey), !talk.clashes(with: dictate) { shortcuts[.dictation] = dictate }
        for purpose in HoldPurpose.allCases {
            KeyboardShortcuts.onKeyDown(for: purpose.name) { [weak self] in self?.onDown(purpose) }
            KeyboardShortcuts.onKeyUp(for: purpose.name) { [weak self] in self?.onUp(purpose) }
        }
        resume()
    }

    func shortcut(for purpose: HoldPurpose) -> TalkShortcut? { shortcuts[purpose] }

    /// Nil turns dictation off and remembers its shortcut.
    func set(_ shortcut: TalkShortcut?, for purpose: HoldPurpose) {
        shortcuts[purpose] = shortcut
        shortcut?.save(for: purpose)
        if purpose == .dictation { UserDefaults.standard.set(shortcut != nil, forKey: Self.dictatesKey) }
        resume()
    }

    func pause() {
        watcher?.cancel()
        fnHotKeys = []
        KeyboardShortcuts.setShortcut(nil, for: .talk)
        KeyboardShortcuts.setShortcut(nil, for: .dictate)
    }

    func resume() {
        pause()
        var holds: [(HoldPurpose, HoldDetector)] = []
        for (purpose, shortcut) in shortcuts {
            switch shortcut {
            case .combination(let combination): KeyboardShortcuts.setShortcut(combination, for: purpose.name)
            case .fnCombination(let combination):
                fnHotKeys.append(FnHotKey(combination, onDown: { [weak self] in self?.onDown(purpose) }, onUp: { [weak self] in self?.onUp(purpose) }))
            case .modifiers(let keys): holds.append((purpose, HoldDetector(keys)))
            }
        }
        if !holds.isEmpty { watch(holds) }
    }

    /// False once any modifier in a combination is released. macOS can miss the key-up in that case.
    func modifiersHeld(for purpose: HoldPurpose) -> Bool {
        guard let shortcut = shortcuts[purpose] else { return false }
        if case .modifiers = shortcut { return true }
        return NSEvent.modifierFlags.isSuperset(of: shortcut.flags)
    }

    /// macOS cannot register modifiers alone as a shortcut, and event monitors need the Accessibility permission.
    /// Reading the current key state needs neither.
    private func watch(_ holds: [(HoldPurpose, HoldDetector)]) {
        watcher = Task { [weak self] in
            var holds = holds
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(25), tolerance: .milliseconds(5))
                guard !Task.isCancelled, let self else { return }
                let pressed = Self.pressed, presses = Self.presses, time = ProcessInfo.processInfo.systemUptime
                for index in holds.indices {
                    let purpose = holds[index].0
                    switch holds[index].1.update(pressed: pressed, presses: presses, time: time) {
                    case .down: onDown(purpose)
                    case .up: onUp(purpose)
                    case .interrupted: onInterrupted(purpose)
                    case nil: break
                    }
                }
            }
        }
    }

    private static var pressed: Set<ModifierKey> {
        ModifierKey.held(flags: CGEventSource.flagsState(.combinedSessionState).rawValue, fn: CGEventSource.keyState(.combinedSessionState, key: ModifierKey.fn.keyCode))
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
    private static var registered: [UInt32: (onDown: () -> Void, onUp: () -> Void)] = [:]
    private static var lastID: UInt32 = 0
    private static var handler: EventHandlerRef?

    private let id: UInt32
    private var hotKey: EventHotKeyRef?

    init(_ shortcut: KeyboardShortcuts.Shortcut, onDown: @escaping () -> Void, onUp: @escaping () -> Void) {
        Self.installHandler()
        Self.lastID += 1
        id = Self.lastID
        Self.registered[id] = (onDown, onUp)
        RegisterEventHotKey(UInt32(shortcut.carbonKeyCode), UInt32(shortcut.carbonModifiers) | Self.mask,
                            EventHotKeyID(signature: Self.signature, id: id), GetEventDispatcherTarget(), 0, &hotKey)
    }

    isolated deinit {
        Self.registered[id] = nil
        if let hotKey { UnregisterEventHotKey(hotKey) }
    }

    private static func installHandler() {
        guard handler == nil else { return }
        let types = [kEventHotKeyPressed, kEventHotKeyReleased].map { EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0)) }
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let isDown = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            // Hot key events arrive on the main thread.
            return MainActor.assumeIsolated {
                guard id.signature == FnHotKey.signature, let hotKey = FnHotKey.registered[id.id] else { return OSStatus(eventNotHandledErr) }
                isDown ? hotKey.onDown() : hotKey.onUp()
                return noErr
            }
        }, types.count, types, nil, &handler)
    }
}

enum CancelShortcut {
    static func setEnabled(_ enabled: Bool, whileHolding shortcut: TalkShortcut?) {
        guard enabled else { return KeyboardShortcuts.disable(.cancel, .cancelWhileHeld) }
        let held = (shortcut?.flags ?? []).intersection([.control, .option, .shift, .command])
        KeyboardShortcuts.setShortcut(held.isEmpty ? nil : .init(.escape, modifiers: held), for: .cancelWhileHeld)
        KeyboardShortcuts.enable(.cancel, .cancelWhileHeld)
    }
}
