import Foundation

/// Starts routing from the live text while Sarvam is still working on the final transcript.
///
/// The guess is used only if the final transcript says the same thing, so nothing ever runs on live text alone.
public actor GuessingRouter {
    private let router: Router
    private let words: WordBook
    private var guess: (key: String, task: Task<Action, any Error>)?

    public init(router: Router, words: WordBook = .init([])) {
        self.router = router
        self.words = words
    }

    public func prepare(_ liveText: String) {
        let command = words.expand(liveText)
        let key = Self.key(command)
        guard !key.isEmpty, key != guess?.key else { return }
        guess?.task.cancel()
        guess = (key, Task { [router] in try await router.route(command) })
    }

    /// Also reports whether the guess was right, for the timing log.
    public func route(_ transcript: String) async throws -> (action: Action, guessed: Bool) {
        let command = words.expand(transcript)
        if let guess, guess.key == Self.key(command), let action = try? await guess.task.value {
            return (action, true)
        }
        guess?.task.cancel()
        return (try await router.route(command), false)
    }

    public func cancel() { guess?.task.cancel() }

    /// Ignores case, spacing and punctuation. Any difference in words means the guess is thrown away.
    static func key(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}
