import AppKit
import VoxCore

// Agent tasks in the user's language, for the pill and the Tasks page.

extension AgentTask {
    /// Nil when it is not about a project.
    var projectName: String? { project.flatMap { $0.isMac ? nil : $0.name } }
    var place: String { projectName ?? agent.title }
    var byline: String { projectName.map { "\(agent.title) · \($0)" } ?? agent.title }

    /// What it is doing now, or how it ended.
    var status: String {
        switch state {
        case .queued: L("Waiting its turn")
        case .starting: L("Starting")
        case .working: activity?.text ?? L("Thinking")
        case .waiting: L("Waiting for you")
        case .finished(.done): L("Done")
        case .finished(.stopped): L("Stopped")
        case .finished(.failed(let failure)): failure.text(agent)
        }
    }

    var failure: AgentFailure? { if case .finished(.failed(let failure)) = state { failure } else { nil } }
    var question: PermissionRequest? { if case .waiting(let request) = state { request } else { nil } }
    var canContinue: Bool { !isActive && sessionID != nil && project != nil }
}

extension AgentActivity {
    var text: String {
        // A command can have several lines, and only the first one or so fits.
        func short(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        func name(_ path: String) -> String { (path as NSString).lastPathComponent }
        return switch self {
        case .thinking: L("Thinking")
        case .reading(let path): L("Reading %@", name(path))
        case .editing(let path): L("Editing %@", name(path))
        case .searching(let words): L("Searching for %@", short(words))
        case .searchingWeb(let words): L("Searching the web for %@", short(words))
        case .running(let command): L("Running %@", short(command))
        }
    }
}

@MainActor extension AgentFailure {
    func text(_ agent: CodingAgent) -> String {
        switch self {
        case .notInstalled: L("%@ isn't installed", agent.title)
        case .notSignedIn: L("Open %@ and sign in", agent.title)
        case .limitReached: L("%@ has reached its limit", agent.title)
        case .quit: L("%@ stopped before finishing", agent.title)
        case .other(let message): message.isEmpty ? L("Something went wrong") : message
        }
    }
}

extension PermissionRequest {
    var title: String {
        switch kind {
        case .command: L("Run this command?")
        case .edit: L("Change this file?")
        case .read: L("Read this file?")
        case .network: L("Use the network?")
        case .other(let tool, _): L("Use %@?", Self.visible(tool))
        }
    }

    /// The exact command, path or address, in full.
    var subject: String {
        switch kind {
        case .command(let text), .edit(let text), .read(let text), .network(let text), .other(_, let text): Self.visible(text)
        }
    }

    /// Some characters are invisible or turn the text around, so a command could look like a different one. Shows their codes instead.
    private static func visible(_ text: String) -> String {
        text.unicodeScalars.reduce(into: "") { shown, scalar in
            let hides = scalar.properties.isBidiControl || scalar.properties.generalCategory == .control && !"\n\t".unicodeScalars.contains(scalar)
            if hides { shown += "\\u{\(String(scalar.value, radix: 16))}" } else { shown.unicodeScalars.append(scalar) }
        }
    }
}

/// Picks up a finished task in the agent's own interface.
enum TerminalSession {
    /// Runs from a file, because Terminal has no other way to be given a command without permission to control it.
    static func open(_ task: AgentTask) async -> Bool {
        guard let folder = task.project?.folder, let session = task.sessionID, let command = await task.agent.find(),
              let script = script(command, task.agent, session: session, in: folder) else { return false }
        let file = FileManager.default.temporaryDirectory.appending(path: "vox-\(UUID().uuidString).command")
        guard FileManager.default.createFile(atPath: file.path, contents: Data(script.utf8), attributes: [.posixPermissions: 0o700]) else { return false }
        return NSWorkspace.shared.open(file)
    }

    /// Nil if the session ID does not look like one. It comes from the agent, so it must not turn into an option or a command.
    static func script(_ command: URL, _ agent: CodingAgent, session: String, in folder: URL) -> String? {
        guard session.wholeMatch(of: /[A-Za-z0-9_][A-Za-z0-9_\-]*/) != nil else { return nil }
        let option = switch agent {
        case .claude: "--resume"
        case .codex: "resume"
        case .openCode: "--session"
        }
        return "#!/bin/sh\nrm -f -- \"$0\"\ncd -- \(quoted(folder.path)) && exec \(quoted(command.path)) \(option) \(quoted(session))\n"
    }

    /// Nothing is special to the shell inside single quotes, except the quote itself.
    private static func quoted(_ text: String) -> String { "'" + text.replacing("'", with: #"'\''"#) + "'" }
}
