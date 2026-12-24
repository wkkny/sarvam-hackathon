import Foundation

/// What Vox tells an agent about a task, besides the user's own words.
enum AgentPrompt {
    static let note = "The request was spoken, so words may be misheard. Work only in this folder. Finish with one or two plain sentences on what changed and what is left."

    static let small = """
        You are Vox, a coding assistant the user talks to. The request was spoken, so words may be misheard. Work only in this folder. Use few tool calls, in parallel when possible. \
        Your last message is read aloud: at most two short sentences that answer exactly what was asked, in plain words with no Markdown. Leave out anything extra you noticed.
        """

    /// The project's own instructions are added here because Vox turns off the settings that would load them.
    static func big(_ folder: URL, instructions name: String) throws -> String {
        guard let file = instructions(name, in: folder) else { return note }
        let text = try String(contentsOf: file, encoding: .utf8)
        return text.isEmpty ? note : "Project \(name):\n\(text)\n\n\(note)"
    }

    /// Not a link, which could lead out of the project.
    static func instructions(_ name: String, in folder: URL) -> URL? {
        let file = folder.appending(path: name)
        return (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true ? file : nil
    }
}

extension AgentFailure {
    /// Nil if the text is about something else.
    init?(text: String) {
        let lower = text.lowercased()
        if ["authentication_failed", "not logged in", "not signed in", "invalid api key", "/login", "authentication_error", "unauthorized"].contains(where: lower.contains) { self = .notSignedIn }
        else if ["rate_limit", "rate limit", "usage limit", "hit your limit", "limit reached", "limit_reached", "429"].contains(where: lower.contains) { self = .limitReached }
        else { return nil }
    }
}
