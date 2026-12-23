import AppKit
import Observation
import VoxCore

enum PillPosition: String, CaseIterable, Identifiable {
    case bottom, top, left, right
    static let key = "pillPosition"

    var id: Self { self }
    var title: String {
        switch self {
        case .bottom: L("Bottom center")
        case .top: L("Top center")
        case .left: L("Left")
        case .right: L("Right")
        }
    }

    var shortTitle: String {
        switch self {
        case .bottom: L("Bottom")
        case .top: L("Top")
        case .left: L("Left")
        case .right: L("Right")
        }
    }

    static var saved: PillPosition {
        get { UserDefaults.standard.string(forKey: key).flatMap(Self.init) ?? .bottom }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}

struct Choice: Identifiable {
    let id = UUID()
    let title: String
    var detail: String?
    var icon: NSImage?
    let run: () -> Void
}

/// One thing that happened, when a command asked for several.
struct ResultLine: Equatable {
    let kind: HistoryItem.Kind
    let text: String
    /// The chip's few words, such as an app's name. Nil uses `text`.
    var label: String?
    var icon: NSImage?
    var isFailure = false

    static func opened(_ app: InstalledApp) -> Self {
        .init(kind: .app, text: L("Opened %@", app.name), label: app.name, icon: NSWorkspace.shared.icon(forFile: app.url.path))
    }

    static func searched(_ site: Site, _ query: String) -> Self {
        .init(kind: .site, text: L("Searched %@", site.name), label: "\(query) · \(site.name)")
    }
}

enum PillState {
    case hidden
    case listening(isReady: Bool)
    case live(String)
    case result(HistoryItem.Kind, String, Duration?)
    /// A result that needs a line of help under it.
    case notice(HistoryItem.Kind, String, help: String)
    case summary([ResultLine], Duration?)
    case answer(String, to: String)
    case choices(String, [Choice])
    case offer(String, Choice)
    case hint(String)
    case agent(AgentMessage)
    case failure(String)

    /// How long to stay on screen. Nil means until the user or the next state ends it.
    var lifetime: Duration? {
        switch self {
        case .hidden, .listening, .live, .choices: nil
        case .result, .hint: .seconds(2)
        case .failure: .seconds(4)
        case .notice: .seconds(6)
        case .summary(let lines, _): .seconds(max(3, Double(lines.reduce(0) { $0 + $1.text.count }) / 12))
        case .offer: .seconds(8)
        // Roughly reading speed, with a floor.
        case .answer(let text, _): .seconds(max(6, Double(text.count) / 12))
        // A question waits for its reply. The agent decides for how long.
        case .agent(let message): message.isQuestion ? nil : .seconds(max(6, Double(message.text.count) / 12))
        }
    }

    /// Whether Return answers it, so the pill needs the keyboard.
    var takesKeyboard: Bool {
        switch self {
        case .choices, .offer: true
        default: false
        }
    }

    /// Esc works in every app while the pill is up. A question can wait for minutes, and other apps need Esc,
    /// so only its close button dismisses it.
    var takesEscape: Bool {
        if case .agent(let message) = self { return !message.isQuestion }
        return true
    }

    /// Whether something the user did not ask for may take its place.
    var canBeReplaced: Bool {
        switch self {
        case .hidden, .result, .hint: true
        default: false
        }
    }

    /// Changes when the pill shows a different kind of content, so text updates do not cross-fade.
    var kind: String {
        switch self {
        case .hidden: "hidden"
        case .listening, .live: "voice"
        case .result: "result"
        case .notice: "notice"
        case .summary: "summary"
        case .answer: "answer"
        case .choices: "choices"
        case .offer: "offer"
        case .hint: "hint"
        case .agent(let message): "agent \(message.id)"
        case .failure: "failure"
        }
    }
}

@Observable
final class PillModel {
    var state = PillState.hidden
    var position = PillPosition.saved
    var level = -96.0
    /// Speaking has ended and the command is being worked out.
    var isWorking = false
    /// The answer on screen is being read aloud.
    var isSpeaking = false
    /// The user asked to read all of an agent's message.
    var isExpanded = false
    /// The words will be typed, not run.
    var isDictating = false
    /// The question the user is replying to, while they speak.
    var replyingTo: AgentMessage?
    /// Such as "fn".
    var shortcut = ""
    var secondsLeft: Int?
    var selection = 0
    var isHovered = false
    /// The pill's frame inside its panel, from the top left.
    @ObservationIgnored var frame = CGRect.zero
    @ObservationIgnored var onDismiss: () -> Void = {}
    @ObservationIgnored var onOpen: (AgentMessage) -> Void = { _ in }
    @ObservationIgnored var onDrag: () -> Void = {}
    @ObservationIgnored var onDrop: (CGSize) -> Void = { _ in }
}
