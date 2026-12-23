import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts
import SwiftUI
import VoxCore

/// Walks the user through choosing a shortcut: hold the keys, let go, then try them.
@Observable
final class ShortcutSetup {
    enum Step: Equatable { case idle, recording, trying, worked }

    let purpose: HoldPurpose
    /// The setup for the other shortcut. Only one can be changed at a time.
    @ObservationIgnored weak var other: ShortcutSetup?
    private(set) var step = Step.idle
    /// Only dictation can be off.
    private(set) var isOn: Bool
    private(set) var shortcut: TalkShortcut
    /// Keys held right now, shown live.
    private(set) var held: [String] = []
    private(set) var problem: String?

    @ObservationIgnored private let trigger: TalkTrigger
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var pressed: Set<ModifierKey> = []
    @ObservationIgnored private var most: Set<ModifierKey> = []
    @ObservationIgnored private var combination: TalkShortcut?
    /// Finds keys that another app takes, because Vox gets no event for them.
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var received: Set<UInt16> = []
    @ObservationIgnored private var isTaken = false

    init(trigger: TalkTrigger, for purpose: HoldPurpose) {
        self.trigger = trigger
        self.purpose = purpose
        shortcut = .saved(for: purpose)
        isOn = trigger.shortcut(for: purpose) != nil
    }

    func turn(on: Bool) {
        cancel()
        // Its old shortcut may be in use for talking by now.
        if on, clash(with: shortcut) != nil { return record() }
        trigger.set(on ? shortcut : nil, for: purpose)
        isOn = on
    }

    func record() {
        other?.cancel()
        trigger.pause()
        clearKeys()
        problem = nil
        step = .recording
        guard monitor == nil else { return }
        watchForTakenKeys()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            // Swallow keys while choosing, so they do not type or trigger menus.
            self?.handle(event) == true ? nil : event
        }
    }

    /// Stops choosing and keeps the shortcut already in use.
    func cancel() {
        guard step != .idle else { return }
        stopMonitor()
        if step == .recording { trigger.resume() }
        problem = nil
        step = .idle
    }

    var canRestoreDefault: Bool { shortcut != purpose.standard && clash(with: purpose.standard) == nil }
    func restoreDefault() { choose(purpose.standard) }

    /// The trigger fired. True if this was a test press, so no command should start.
    func handleTestPress() -> Bool {
        guard step == .trying else { return false }
        step = .worked
        return true
    }

    // MARK: Recording

    /// Not private, so the debug snapshots can drive it.
    func handle(_ event: NSEvent) -> Bool {
        guard step == .recording else { return false }
        switch event.type {
        case .flagsChanged:
            guard let key = ModifierKey(keyCode: event.keyCode) else { return true }
            if pressed.remove(key) == nil { pressed.insert(key) }
            // Correct for any release that happened while another app was in front.
            if event.modifierFlags.isDisjoint(with: [.control, .option, .shift, .command, .function]) { pressed = [] }
            most.formUnion(pressed)
            if !pressed.isEmpty, !isTaken { problem = nil }
            if combination == nil { held = TalkShortcut.modifiers(most).keycaps }
            if pressed.isEmpty { finish() }
        case .keyDown where !event.isARepeat:
            if event.keyCode == UInt16(kVK_Escape), pressed.isEmpty {
                cancel()
                return true
            }
            problem = nil
            isTaken = false
            received.insert(event.keyCode)
            combination = KeyboardShortcuts.Shortcut(event: event).map { Self.shortcut($0, withFn: pressed.contains(.fn)) }
            if let combination { held = combination.keycaps }
        case .keyUp:
            if combination != nil, pressed.isEmpty { finish() }
        default: break
        }
        return true
    }

    private func finish() {
        // The message about it is already showing.
        if isTaken { return clearKeys() }
        let candidate: TalkShortcut
        if let combination { candidate = combination } else if !most.isEmpty { candidate = .modifiers(most) } else { return }
        clearKeys()
        if let problem = Self.problem(with: candidate) ?? clash(with: candidate) {
            self.problem = problem
            return
        }
        choose(candidate)
    }

    private func choose(_ shortcut: TalkShortcut) {
        stopMonitor()
        problem = nil
        self.shortcut = shortcut
        trigger.set(shortcut, for: purpose)
        isOn = true
        step = .trying
    }

    private func clearKeys() {
        pressed = []
        most = []
        combination = nil
        isTaken = false
        held = []
    }

    /// fn is needed to type F5 and the like on a laptop, so there it is not part of the shortcut.
    private static func shortcut(_ shortcut: KeyboardShortcuts.Shortcut, withFn hasFn: Bool) -> TalkShortcut {
        hasFn && !isFunctionKey(shortcut) ? .fnCombination(shortcut) : .combination(shortcut)
    }

    private static func isFunctionKey(_ shortcut: KeyboardShortcuts.Shortcut) -> Bool {
        shortcut.key.map { [.f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10, .f11, .f12, .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20].contains($0) } ?? false
    }

    private func watchForTakenKeys() {
        received = []
        watcher = Task { [weak self] in
            let keys = (0..<128).map(UInt16.init).filter { ModifierKey(keyCode: $0) == nil && $0 != UInt16(kVK_CapsLock) }
            func down() -> Set<UInt16> { Set(keys.filter { CGEventSource.keyState(.combinedSessionState, key: $0) }) }
            // Such as the Space that pressed Change.
            var ignored = down(), waiting: Set<UInt16> = []
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled, let self else { return }
                let now = down()
                ignored.formIntersection(now)
                // Down for two checks in a row, with no event.
                if let key = waiting.intersection(now).subtracting(received).first, !pressed.isEmpty { showTaken(key) }
                waiting = NSApp.isActive ? now.subtracting(ignored) : []
                ignored.formUnion(received.intersection(now))
                received.formIntersection(now)
            }
        }
    }

    private func showTaken(_ key: UInt16) {
        guard step == .recording, !isTaken, combination == nil else { return }
        let flags = TalkShortcut.modifiers(pressed).flags
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                           characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: key),
              let shortcut = KeyboardShortcuts.Shortcut(event: event) else { return }
        let taken = Self.shortcut(shortcut, withFn: pressed.contains(.fn))
        isTaken = true
        held = taken.keycaps
        problem = Self.isUsedByMacOS(taken) ? L("macOS already uses %@. Try another.", taken.description) : L("Another app already uses %@. Try another.", taken.description)
    }

    private func stopMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        watcher?.cancel()
        clearKeys()
    }

    private func clash(with shortcut: TalkShortcut) -> String? {
        guard let used = trigger.shortcut(for: purpose.other), used.clashes(with: shortcut) else { return nil }
        return purpose == .command ? L("You already hold %@ to dictate. Try another.", used.description) : L("You already hold %@ to talk. Try another.", used.description)
    }

    static func problem(with shortcut: TalkShortcut) -> String? {
        let name = shortcut.description
        switch shortcut {
        case .modifiers(let keys):
            if ModifierKey.canHold(keys) { return nil }
            let isShift = !keys.isDisjoint(with: [.shift, .rightShift])
            return isShift ? L("%@ alone is used for typing. Add another key.", name)
                : L("%@ alone is used for typing. Add another key, or hold the %@ on the right.", name, name)
        case .combination(let combination):
            if combination.modifiers.isDisjoint(with: [.control, .option, .command]), !isFunctionKey(combination) {
                return L("%@ is used for typing. Add ⌃, ⌥ or ⌘.", name)
            }
            return isUsedByMacOS(shortcut) ? L("macOS already uses %@. Try another.", name) : nil
        case .fnCombination: return isUsedByMacOS(shortcut) ? L("macOS already uses %@. Try another.", name) : nil
        }
    }

    private static func isUsedByMacOS(_ shortcut: TalkShortcut) -> Bool {
        let keyCode: Int, modifiers: Int
        switch shortcut {
        case .combination(let combination): (keyCode, modifiers) = (combination.carbonKeyCode, combination.carbonModifiers)
        case .fnCombination(let combination): (keyCode, modifiers) = (combination.carbonKeyCode, combination.carbonModifiers | kEventKeyModifierFnMask)
        case .modifiers: return false
        }
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return keys.contains {
            $0[kHISymbolicHotKeyEnabled] as? Bool == true
                && $0[kHISymbolicHotKeyCode] as? Int == keyCode
                && $0[kHISymbolicHotKeyModifiers] as? Int == modifiers
        }
    }
}

/// How to stop macOS from also reacting to fn. Vox never changes that setting itself.
struct FnNotice: View {
    var body: some View {
        HStack(spacing: 12) {
            Text(L("macOS also uses fn. Set “Press 🌐 key to” to “Do Nothing”.")).role(.small).foregroundStyle(Color.quiet)
                .fixedSize(horizontal: false, vertical: true)
            Button(L("Keyboard settings"), action: FnKey.openSettings).buttonStyle(.secondary)
        }
    }
}

struct ShortcutSetupView: View {
    let setup: ShortcutSetup

    var body: some View {
        ControlRow(name: setup.purpose == .command ? L("Talk shortcut") : L("Dictation"), detail: setup.purpose == .command ? nil : L("Types what you say.")) {
            if setup.step == .idle, setup.isOn { Keycaps(labels: setup.shortcut.keycaps, isActive: false).padding(.trailing, 4) }
            switch setup.step {
            case .idle, .trying: if setup.isOn { Button(L("Change")) { setup.record() }.buttonStyle(.secondary) }
            case .recording: Button(L("Cancel")) { setup.cancel() }.buttonStyle(.secondary)
            case .worked: Button(L("Done")) { setup.cancel() }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
            }
            if setup.purpose == .dictation, setup.step == .idle {
                Toggle(L("Dictation"), isOn: Binding(get: { setup.isOn }, set: { setup.turn(on: $0) })).labelsHidden().toggleStyle(VoxSwitch()).padding(.leading, 4)
            }
        } below: {
            if setup.step != .idle {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).role(.label)
                        Text(detail).role(.small).foregroundStyle(setup.problem == nil ? Color.quiet : .danger).lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                        if setup.step == .recording, setup.canRestoreDefault {
                            Button(L("Use %@ instead", setup.purpose.standard.description)) { setup.restoreDefault() }.buttonStyle(.quiet)
                        }
                    }
                    Spacer(minLength: 0)
                    Keycaps(labels: setup.step == .recording ? setup.held : setup.shortcut.keycaps, isActive: setup.step != .trying, size: .large)
                        .frame(minHeight: 40).fixedSize()
                }
            }
        }
    }

    private var title: String {
        switch setup.step {
        case .idle: L("Hold to talk")
        case .recording: L("Hold the keys you want, then let go")
        case .trying: L("Now hold it to try it")
        case .worked: L("It works")
        }
    }

    private var detail: String {
        if let problem = setup.problem { return problem }
        return switch setup.step {
        case .idle: ""
        case .recording: L("One key, such as right ⌥ or fn, or a combination, such as ⌃ ⌥ Space.")
        case .trying: L("If nothing happens, another app is using it. Choose a different one.")
        case .worked: L("Hold %@ in any app, speak, then let go.", setup.shortcut.description)
        }
    }
}
