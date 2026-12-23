import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts
import SwiftUI
import VoxCore

/// Walks the user through choosing a talk shortcut: hold the keys, let go, then try them.
@Observable
final class ShortcutSetup {
    enum Step: Equatable { case idle, recording, trying, worked }

    private(set) var step = Step.idle
    private(set) var shortcut: TalkShortcut
    /// Keys held right now, shown live.
    private(set) var held: [String] = []
    private(set) var problem: String?

    @ObservationIgnored private let trigger: TalkTrigger
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var pressed: Set<ModifierKey> = []
    @ObservationIgnored private var most: Set<ModifierKey> = []
    @ObservationIgnored private var combination: KeyboardShortcuts.Shortcut?

    init(trigger: TalkTrigger) {
        self.trigger = trigger
        shortcut = trigger.shortcut
    }

    func record() {
        trigger.pause()
        clearKeys()
        problem = nil
        step = .recording
        guard monitor == nil else { return }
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

    func restoreDefault() { choose(.standard) }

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
            if !pressed.isEmpty { problem = nil }
            if combination == nil { held = TalkShortcut.modifiers(most).keycaps }
            if pressed.isEmpty { finish() }
        case .keyDown where !event.isARepeat:
            if event.keyCode == UInt16(kVK_Escape), pressed.isEmpty {
                cancel()
                return true
            }
            problem = nil
            combination = KeyboardShortcuts.Shortcut(event: event)
            if let combination { held = TalkShortcut.combination(combination).keycaps }
        case .keyUp:
            if combination != nil, pressed.isEmpty { finish() }
        default: break
        }
        return true
    }

    private func finish() {
        let candidate: TalkShortcut
        if let combination { candidate = .combination(combination) } else if !most.isEmpty { candidate = .modifiers(most) } else { return }
        clearKeys()
        if let problem = Self.problem(with: candidate) {
            self.problem = problem
            return
        }
        choose(candidate)
    }

    private func choose(_ shortcut: TalkShortcut) {
        stopMonitor()
        problem = nil
        self.shortcut = shortcut
        trigger.set(shortcut)
        step = .trying
    }

    private func clearKeys() {
        pressed = []
        most = []
        combination = nil
        held = []
    }

    private func stopMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        clearKeys()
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
            let isFunctionKey = (combination.key.map { [.f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10, .f11, .f12, .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20].contains($0) }) ?? false
            if combination.modifiers.isDisjoint(with: [.control, .option, .command]), !isFunctionKey {
                return L("%@ is used for typing. Add ⌃, ⌥ or ⌘.", name)
            }
            return isUsedByMacOS(combination) ? L("macOS already uses %@. Try another.", name) : nil
        }
    }

    private static func isUsedByMacOS(_ shortcut: KeyboardShortcuts.Shortcut) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return keys.contains {
            $0[kHISymbolicHotKeyEnabled] as? Bool == true
                && $0[kHISymbolicHotKeyCode] as? Int == shortcut.carbonKeyCode
                && $0[kHISymbolicHotKeyModifiers] as? Int == shortcut.carbonModifiers
        }
    }
}

struct ShortcutSetupView: View {
    let setup: ShortcutSetup

    var body: some View {
        ControlRow(name: L("Shortcut")) {
            if setup.step == .idle { Keycaps(labels: setup.shortcut.keycaps, isActive: false).padding(.trailing, 4) }
            switch setup.step {
            case .idle, .trying: Button(L("Change")) { setup.record() }.buttonStyle(.secondary)
            case .recording: Button(L("Cancel")) { setup.cancel() }.buttonStyle(.secondary)
            case .worked: Button(L("Done")) { setup.cancel() }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
            }
        } below: {
            if setup.step != .idle {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).role(.label)
                        Text(detail).role(.small).foregroundStyle(setup.problem == nil ? Color.quiet : .danger).lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                        if setup.step == .recording, setup.shortcut != .standard {
                            Button(L("Use %@ instead", TalkShortcut.standard.description)) { setup.restoreDefault() }.buttonStyle(.quiet)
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
