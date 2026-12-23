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

    /// A lone left modifier or Shift is held all the time in normal typing, so it cannot also mean "talk".
    public static func canHold(_ keys: Set<ModifierKey>) -> Bool {
        switch keys.count {
        case 0: false
        case 1: [.fn, .rightOption, .rightCommand, .rightControl].contains(keys.first!)
        default: true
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
