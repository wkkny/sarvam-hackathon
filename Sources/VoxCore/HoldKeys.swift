import Foundation

/// A physical modifier key. Left and right are separate, so right Option can talk while left Option still types accents.
public enum ModifierKey: String, Codable, CaseIterable, Sendable {
    case fn, control, option, shift, command, rightControl, rightOption, rightShift, rightCommand

    public var keyCode: UInt16 {
        switch self {
        case .fn: 63
        case .control: 59
        case .option: 58
        case .shift: 56
        case .command: 55
        case .rightControl: 62
        case .rightOption: 61
        case .rightShift: 60
        case .rightCommand: 54
        }
    }

    public init?(keyCode: UInt16) {
        guard let key = Self.allCases.first(where: { $0.keyCode == keyCode }) else { return nil }
        self = key
    }

    public var label: String {
        switch self {
        case .fn: "fn"
        case .control: "⌃"
        case .option: "⌥"
        case .shift: "⇧"
        case .command: "⌘"
        case .rightControl: "Right ⌃"
        case .rightOption: "Right ⌥"
        case .rightShift: "Right ⇧"
        case .rightCommand: "Right ⌘"
        }
    }

    /// The keys held down, from the current event flags. Asking macOS about each key by its code is not enough: it
    /// reports right Option as left Option. fn has no side, so its own state is used, as arrow keys also set its flag.
    public static func held(flags: UInt64, fn: Bool) -> Set<ModifierKey> {
        // The flag for either side, then the ones for left and right. See IOLLEvent.h.
        let sides: [(either: UInt64, left: (UInt64, ModifierKey), right: (UInt64, ModifierKey))] = [
            (0x40000, (0x1, .control), (0x2000, .rightControl)),
            (0x80000, (0x20, .option), (0x40, .rightOption)),
            (0x20000, (0x2, .shift), (0x4, .rightShift)),
            (0x100000, (0x8, .command), (0x10, .rightCommand)),
        ]
        var held: Set<ModifierKey> = fn ? [.fn] : []
        for side in sides where flags & side.either != 0 {
            let keys = [side.left, side.right].filter { flags & $0.0 != 0 }.map(\.1)
            // Keys sent by an app may not say which side.
            held.formUnion(keys.isEmpty ? [side.left.1] : keys)
        }
        return held
    }

    var leftSide: ModifierKey {
        switch self {
        case .rightControl: .control
        case .rightOption: .option
        case .rightShift: .shift
        case .rightCommand: .command
        default: self
        }
    }

    /// A lone left modifier or Shift is held all the time in normal typing, so it cannot also mean "talk".
    public static func canHold(_ keys: Set<ModifierKey>) -> Bool {
        switch keys.count {
        case 0: false
        case 1: [.fn, .rightOption, .rightCommand, .rightControl].contains(keys.first!)
        default: true
        }
    }
}

/// The keys of a shortcut, to check that two shortcuts can be used side by side.
public struct ShortcutKeys: Equatable, Sendable {
    /// In a combination these are the left keys, which stand for either side.
    let modifiers: Set<ModifierKey>
    /// Nil if the shortcut is modifiers alone.
    let key: Int?

    public init(_ modifiers: Set<ModifierKey>, key: Int? = nil) {
        self.modifiers = modifiers
        self.key = key
    }

    /// Whether the two are the same, or pressing one starts with holding the other.
    public func clashes(with other: ShortcutKeys) -> Bool {
        switch (key, other.key) {
        case (nil, nil): return modifiers.isSubset(of: other.modifiers) || other.modifiers.isSubset(of: modifiers)
        // fn is ignored, because macOS does not always tell fn ⌃ Space and ⌃ Space apart.
        case (let key?, let otherKey?): return key == otherKey && modifiers.subtracting([.fn]) == other.modifiers.subtracting([.fn])
        case (_?, nil): return other.clashes(with: self)
        case (nil, _?):
            let sides = Set(modifiers.map(\.leftSide))
            // Right ⌥ and ⌃⌥ Space fit together: the left keys are free for the combination, and ⌃ stops the hold.
            return sides == other.modifiers || sides.isSubset(of: other.modifiers) && !sides.isDisjoint(with: modifiers)
        }
    }
}

/// Works out when a set of modifier keys is being held to talk, rather than used in a shortcut such as Option + arrow.
public struct HoldDetector: Sendable {
    public enum Event: Equatable, Sendable { case down, up, interrupted }

    /// Long enough to ignore a quick tap or the start of another shortcut, short enough to feel instant.
    static let delay = 0.12

    private enum State { case idle, arming(since: Double, presses: UInt32), held(presses: UInt32), waitingForRelease }
    private let target: Set<ModifierKey>
    private var state = State.idle

    public init(_ target: Set<ModifierKey>) { self.target = target }

    /// - Parameter presses: a running count of ordinary key presses and clicks. A change means another shortcut is in use.
    public mutating func update(pressed: Set<ModifierKey>, presses: UInt32, time: Double) -> Event? {
        switch state {
        case .idle:
            if pressed == target { state = .arming(since: time, presses: presses) }
            else if !pressed.isSubset(of: target) { state = .waitingForRelease }
        case .arming(let since, let before):
            if pressed != target || presses != before { state = pressed.isEmpty ? .idle : .waitingForRelease }
            else if time - since >= Self.delay {
                state = .held(presses: before)
                return .down
            }
        case .held(let before):
            if presses != before {
                state = .waitingForRelease
                return .interrupted
            }
            if !target.isSubset(of: pressed) {
                state = pressed.isEmpty ? .idle : .waitingForRelease
                return .up
            }
        case .waitingForRelease:
            if pressed.isEmpty { state = .idle }
        }
        return nil
    }
}
