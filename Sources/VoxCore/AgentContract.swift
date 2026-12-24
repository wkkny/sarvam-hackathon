import Foundation

// What the agent sessions, the task engine, the router and the interface share. See SPEC-agents.md.

/// A folder an agent works in.
public struct Project: Codable, Hashable, Identifiable, Sendable {
    public let folder: URL
    public init(folder: URL) { self.folder = folder.standardizedFileURL }
    public var id: String { folder.path }
    public var name: String { folder.lastPathComponent }

    /// For work that is about the Mac or the user's accounts, not about code. The agent starts in an empty folder of Vox's own, because
    /// agents read and change whatever is in the folder they start in. For anything else they ask Vox.
    public static let mac = Project(folder: .applicationSupportDirectory.appending(path: "Vox/Workspace", directoryHint: .isDirectory))
    public var isMac: Bool { folder.path == Self.mac.folder.path }
}

public enum JobSize: String, Codable, Sendable {
    /// One question, lookup or tiny edit. Uses a fast model, low effort and Vox's own short prompt.
    case small
    /// Uses the agent's own model, effort and prompt, and the project's own instructions.
    case big
    /// A live fact from the internet. Has web search and nothing else, and no project.
    case lookUp
}

/// How to start an agent.
public struct AgentJob: Sendable {
    public let size: JobSize
    /// Nil only for `lookUp`.
    public let project: Project?
    /// Nil uses the default for the size.
    public let model: String?
    /// Continues an earlier session.
    public let sessionID: String?

    public init(size: JobSize, project: Project?, model: String? = nil, sessionID: String? = nil) {
        self.size = size
        self.project = project
        self.model = model
        self.sessionID = sessionID
    }
}

/// One running agent. The rest of Vox never checks which one it is.
public protocol AgentSession: Sendable {
    /// Everything the agent does, in order. Read by one consumer. Ends when the process does.
    var events: AsyncStream<AgentEvent> { get }
    /// Starts a turn. A turn always ends with exactly one `finished`, even if the process dies.
    func send(_ prompt: String) async throws
    func answer(_ request: PermissionRequest, _ decision: PermissionDecision) async throws
    /// Ends the turn and the process.
    func stop() async
}

public enum AgentEvent: Equatable, Sendable {
    /// The ID that continues this session later.
    case started(sessionID: String)
    case activity(AgentActivity)
    case needsPermission(PermissionRequest)
    /// The agent no longer needs an answer to the request with this ID.
    case withdrawn(String)
    /// Text for the user. The last one before `finished` is the result.
    case message(String)
    case finished(AgentOutcome, TokenUse?)
}

/// What the agent is doing now. The interface puts it into the user's language.
public enum AgentActivity: Codable, Equatable, Sendable {
    case thinking
    case reading(String), editing(String)
    case searching(String)
    case searchingWeb(String)
    case running(String)
}

public struct TokenUse: Codable, Equatable, Sendable {
    /// Includes what was read from the cache.
    public var input: Int
    public var output: Int
    public init(input: Int, output: Int) { self.input = input; self.output = output }
}

/// Something the agent may not do until the user says yes.
public struct PermissionRequest: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: Codable, Equatable, Sendable {
        /// Exactly as the agent will run it.
        case command(String)
        case edit(path: String)
        case read(path: String)
        case network(String)
        /// A tool Vox does not know, with its input as text.
        case other(tool: String, input: String)
    }

    /// The agent's own ID for the question.
    public let id: String
    public let kind: Kind
    /// The agent's description, such as "Run the tests". A hint only: the command is what counts.
    public let reason: String?

    public init(id: String, kind: Kind, reason: String? = nil) {
        self.id = id
        self.kind = kind
        self.reason = reason
    }
}

public enum PermissionDecision: Equatable, Sendable {
    case allow
    /// The message goes to the agent, such as what the user said instead of yes.
    case deny(message: String)
}

public enum AgentOutcome: Codable, Equatable, Sendable {
    case done, stopped
    case failed(AgentFailure)
}

public enum AgentFailure: Codable, Equatable, Error, Sendable {
    case notInstalled, notSignedIn, limitReached
    /// The process ended before the work did.
    case quit
    case other(String)
}

/// One piece of work, as the pill, the Tasks page and History show it.
public struct AgentTask: Codable, Equatable, Identifiable, Sendable {
    public enum State: Codable, Equatable, Sendable {
        /// Another task is using the project, or three are already running.
        case queued
        case starting, working
        case waiting(PermissionRequest)
        case finished(AgentOutcome)
    }

    /// A question the user answered.
    public struct Answered: Codable, Equatable, Sendable {
        public let request: PermissionRequest
        public let allowed: Bool
        public init(request: PermissionRequest, allowed: Bool) { self.request = request; self.allowed = allowed }
    }

    public let id: UUID
    public let agent: CodingAgent
    /// Nil for a look up on the internet.
    public let project: Project?
    public var size: JobSize
    /// What the user said. The latest one, if the task was continued.
    public var request: String
    public var state: State
    public var activity: AgentActivity?
    public var sessionID: String?
    /// The agent's last message, as Markdown.
    public var result: String?
    /// One or two sentences to speak, in the user's language.
    public var summary: String?
    public var changedFiles: [String]
    public var answered: [Answered]
    public var tokens: TokenUse?
    public var started: Date
    public var ended: Date?

    public init(id: UUID = UUID(), agent: CodingAgent, project: Project?, size: JobSize, request: String, state: State = .queued, activity: AgentActivity? = nil,
                sessionID: String? = nil, result: String? = nil, summary: String? = nil, changedFiles: [String] = [], answered: [Answered] = [],
                tokens: TokenUse? = nil, started: Date = Date(), ended: Date? = nil) {
        self.id = id
        self.agent = agent
        self.project = project
        self.size = size
        self.request = request
        self.state = state
        self.activity = activity
        self.sessionID = sessionID
        self.result = result
        self.summary = summary
        self.changedFiles = changedFiles
        self.answered = answered
        self.tokens = tokens
        self.started = started
        self.ended = ended
    }

    public var isActive: Bool { if case .finished = state { false } else { true } }
}

/// Work to give an agent, as the user said it. The task engine picks what is left out.
public struct WorkRequest: Equatable, Sendable {
    /// In full, in the words the user used.
    public var task: String
    public var size: JobSize
    public var agent: CodingAgent?
    /// As spoken, so it may be misheard.
    public var project: String?
    /// Adds to the latest task instead of starting a new one.
    public var continues: Bool
    /// About the Mac or an account, not code in a project.
    public var isOnMac: Bool

    public init(task: String, size: JobSize, agent: CodingAgent? = nil, project: String? = nil, continues: Bool = false, isOnMac: Bool = false) {
        self.task = task
        self.size = size
        self.agent = agent
        self.project = project
        self.continues = continues
        self.isOnMac = isOnMac
    }
}

public enum TaskCommand: String, Codable, Sendable { case status, stop }
