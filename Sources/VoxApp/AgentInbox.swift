import AppKit
import VoxCore

/// What agents are waiting to say or ask, shown one at a time and never over the user's own command.
final class AgentInbox {
    private struct Entry {
        let message: AgentMessage
        var hasBeenSpoken = false
        var finish: ((CLIReply) -> Void)?
    }

    private static let limit = 5
    private let pill: PillPanel
    private var entries: [Entry] = []
    private var shownAt: ContinuousClock.Instant?

    /// Whether the user is recording or a command is running.
    var isBusy: () -> Bool = { false }
    /// Reads a message aloud. The closure says whether it was heard to the end.
    var speak: (AgentMessage, @escaping (Bool) -> Void) -> Void = { _, done in done(true) }
    var stopSpeaking: () -> Void = {}
    var record: (AgentMessage, String?) -> Void = { _, _ in }

    init(pill: PillPanel) { self.pill = pill }

    /// Returns when a question is answered, or for `say`, at once unless the agent wants to wait.
    func post(_ message: AgentMessage, waits: Bool, timeout: Int?) async -> CLIReply {
        guard entries.count < Self.limit else { return .failure(.busy, "The user already has \(Self.limit) messages waiting. Try again later") }
        guard waits else {
            entries.append(.init(message: message))
            showNext()
            return .init(message: "Sent")
        }
        let deadline = timeout.map { seconds in
            Task { [weak self] in
                try await Task.sleep(for: .seconds(seconds))
                self?.finish(message.id, .failure(.timeout, "No reply within \(seconds) seconds"))
            }
        }
        defer { deadline?.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                entries.append(.init(message: message) { done.resume(returning: $0) })
                showNext()
            }
        } onCancel: {
            // The agent stopped waiting, so nobody would hear the reply.
            Task { @MainActor [weak self] in self?.finish(message.id, .failure(.failed, "Cancelled")) }
        }
    }

    // MARK: Showing

    /// The question on screen, if it has been there long enough for the user to have seen it before pressing the shortcut.
    var questionToAnswer: AgentMessage? {
        guard case .agent(let message) = pill.model.state, message.isQuestion, let shownAt, ContinuousClock.now - shownAt > .milliseconds(500) else { return nil }
        return message
    }

    func isWaiting(for message: AgentMessage) -> Bool { entries.contains { $0.message.id == message.id } }

    /// Shows the first message, or brings back a question that something else covered.
    func showNext() {
        guard let entry = entries.first, !isBusy(), pill.model.state.canBeReplaced else { return }
        pill.show(.agent(entry.message))
        shownAt = .now
        guard !entry.hasBeenSpoken else { return }
        speak(entry.message) { [weak self] wasHeard in self?.spoken(entry.message, wasHeard: wasHeard) }
    }

    private func spoken(_ message: AgentMessage, wasHeard: Bool) {
        // Cut off by the user's own command. Say it again when it comes back.
        guard wasHeard, let index = entries.firstIndex(where: { $0.message.id == message.id }) else { return }
        entries[index].hasBeenSpoken = true
        guard !message.isQuestion else { return }
        // Heard, so it is done. It stays on screen long enough to read.
        let entry = entries.remove(at: index)
        record(message, nil)
        entry.finish?(.init(message: "Spoken"))
    }

    // MARK: Finishing

    func answer(_ message: AgentMessage, _ transcript: String) -> Bool {
        guard let index = entries.firstIndex(where: { $0.message.id == message.id }) else { return false }
        let entry = entries.remove(at: index)
        record(message, transcript)
        var reply = CLIReply()
        reply.transcript = transcript
        entry.finish?(reply)
        return true
    }

    /// The user closed the message on screen.
    func dismiss(_ message: AgentMessage) { finish(message.id, .failure(.dismissed, "The user dismissed it")) }

    private func finish(_ id: UUID, _ reply: CLIReply) {
        guard let index = entries.firstIndex(where: { $0.message.id == id }) else { return }
        let entry = entries.remove(at: index)
        record(entry.message, nil)
        entry.finish?(reply)
        if case .agent(let message) = pill.model.state, message.id == id {
            stopSpeaking()
            pill.hide()
        }
    }
}

/// The icon of an agent's app, read from the copy on this Mac.
enum AgentIcon {
    private static let apps = [
        ("claude", ["com.anthropic.claudefordesktop"]), ("codex", ["com.openai.codex", "com.openai.chat"]), ("chatgpt", ["com.openai.chat", "com.openai.codex"]),
        ("cursor", ["com.todesktop.230313mzl4w4u92"]),
    ]
    private static var found: [String: NSImage?] = [:]

    static func image(for sender: String) -> NSImage? {
        let name = sender.lowercased()
        if let known = found[name] { return known }
        let ids = apps.first { name.contains($0.0) }?.1 ?? []
        let image = ids.lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first.map { NSWorkspace.shared.icon(forFile: $0.path) }
        found[name] = .some(image)
        return image
    }
}
