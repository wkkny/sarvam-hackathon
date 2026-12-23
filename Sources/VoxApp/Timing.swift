import Foundation

/// When each step of a command happened. Saved without any transcript.
struct Timing {
    enum Step: String { case firstAudio, firstPartial, keyUp, transcript, route, action, speech }

    private let start = ContinuousClock.now
    private var marks: [Step: Duration] = [:]
    /// The early guess from the live text matched the final transcript.
    var guessed = false

    var sinceStart: Duration { ContinuousClock.now - start }

    /// Records the first time a step happens. Returns the time since key up, which is the wait the user notices.
    @discardableResult
    mutating func mark(_ step: Step) -> Duration? {
        if marks[step] == nil { marks[step] = sinceStart }
        guard let keyUp = marks[.keyUp], let mark = marks[step] else { return nil }
        return mark - keyUp
    }

    static let file = URL.applicationSupportDirectory.appending(path: "Vox/timings.jsonl")

    func save() {
        var entry: [String: Any] = ["date": Date.now.formatted(.iso8601), "guessed": guessed]
        for (step, time) in marks { entry[step.rawValue] = Int(time / .milliseconds(1)) }
        guard var line = try? JSONSerialization.data(withJSONObject: entry, options: .sortedKeys) else { return }
        line.append(0x0A)
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let handle = try? FileHandle(forWritingTo: Self.file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: Self.file)
        }
    }
}
