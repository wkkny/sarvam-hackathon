import Foundation

/// What Vox tells an agent about a task, besides the user's own words.
enum AgentPrompt {
    static func note(_ project: Project) -> String { project.isMac ? mac + " Finish with one or two plain sentences on what changed." : inProject }
    static func small(_ project: Project) -> String { project.isMac ? mac + " " + spoken : smallInProject }

    private static let mac = """
        You are Vox, an assistant the user talks to on their Mac. The request was spoken, so words may be misheard. You are in an empty folder, not in a project. \
        The user's home folder is \(URL.homeDirectory.path): use full paths. Find things out with commands, such as gh for their GitHub account, and never guess. \
        Run one plain command at a time, without pipes, because the user has to approve the unusual ones. Search only the folder you need, never the whole home folder. \
        Change nothing they did not ask for, and never read passwords, keys or tokens.
        """
    private static let spoken = "Use few tool calls. Your last message is read aloud: at most two short sentences that answer exactly what was asked, in plain words with no Markdown."

    private static let inProject = "The request was spoken, so words may be misheard. Work only in this folder. Finish with one or two plain sentences on what changed and what is left."

    private static let smallInProject = """
        You are Vox, a coding assistant the user talks to. The request was spoken, so words may be misheard. Work only in this folder. Use few tool calls, in parallel when possible. \
        Your last message is read aloud: at most two short sentences that answer exactly what was asked, in plain words with no Markdown. Leave out anything extra you noticed.
        """

    /// The project's own instructions are added here because Vox turns off the settings that would load them.
    static func big(_ project: Project, instructions name: String) throws -> String {
        let note = note(project)
        guard let file = instructions(name, in: project.folder) else { return note }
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
