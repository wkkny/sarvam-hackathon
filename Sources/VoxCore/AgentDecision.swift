import Foundation

/// What the agent needs to know to work out a command. Its company gets all of this, so it holds names only.
public struct DecisionState: Sendable {
    public struct Playing: Sendable {
        /// Such as "Spotify".
        public let player: String
        public let isPaused: Bool
        public init(player: String, isPaused: Bool) { self.player = player; self.isPaused = isPaused }
    }

    public var apps: AppIndex
    public var front: String?
    public var playing: Playing?
    public var projects: [String]
    /// The latest one in a project. Look ups cannot be continued.
    public var latestTask: AgentTask?
    /// The agent's question about the last command, if the user may be answering it now.
    public var asked: Asked?

    public struct Asked: Sendable {
        public let command: String, question: String
        public init(command: String, question: String) { self.command = command; self.question = question }
    }

    public init(apps: AppIndex, front: String? = nil, playing: Playing? = nil, projects: [String] = [], latestTask: AgentTask? = nil, asked: Asked? = nil) {
        self.apps = apps
        self.front = front
        self.playing = playing
        self.projects = projects
        self.latestTask = latestTask
        self.asked = asked
    }

    func json(now: Date) -> JSON {
        var fields: [(String, JSON)] = [("apps", .array(apps.apps.map { .string($0.name) }))]
        if let front { fields.append(("front", .string(front))) }
        if let playing { fields.append(("playing", ["player": .string(playing.player), "state": playing.isPaused ? "paused" : "playing"])) }
        fields.append(("projects", .array(projects.map { .string($0) })))
        if let latestTask, let project = latestTask.project {
            var task: [(String, JSON)] = [("agent", .string(latestTask.agent.rawValue.lowercased())), ("project", project.isMac ? nil : .string(project.name)),
                                          ("request", .string(String(latestTask.request.prefix(200)))), ("state", .string(latestTask.state.name))]
            if let ended = latestTask.ended { task.append(("ended_minutes_ago", .number((max(0, now.timeIntervalSince(ended)) / 60).rounded()))) }
            fields.append(("task", .object(task)))
        }
        if let asked { fields.append(("asked", ["command": .string(asked.command), "question": .string(asked.question)])) }
        return .object(fields)
    }
}

private extension AgentTask.State {
    var name: String {
        switch self {
        case .queued: "queued"
        case .starting, .working: "working"
        case .waiting: "waiting for the user"
        case .finished(.done): "done"
        case .finished(.stopped): "stopped"
        case .finished(.failed): "failed"
        }
    }
}

/// Asks the default agent what a command means. It can only name actions from a fixed list.
public struct Decider: Sendable {
    /// Also chooses between files, so that one waiting agent does both.
    public let model: BackupModel

    /// Nil if the agent is not installed. A nil model is the agent's fast default.
    public init?(_ agent: CodingAgent, model: String?) async {
        guard let model = await BackupModel(agent, model: model, rules: AgentRules.text) else { return nil }
        self.model = model
    }

    /// Call when the shortcut is pressed.
    public func warmUp() async { await model.warmUp() }

    public func stop() async { await model.stop() }

    /// Throws after 6 seconds, and when the agent is signed out, at its limit, or makes no sense. Sarvam's router then takes over.
    public func decide(_ command: String, state: DecisionState, language: AnswerLanguage) async throws -> Plan {
        let now = Date()
        let reply = try await model.ask(Self.message(command, state: state, language: language, now: now), timeout: .seconds(6))
        return try Self.plan(from: reply, for: command, state: state, language: language, now: now)
    }

    /// Everything the user or the Mac named is inside JSON strings, so it cannot pass for part of the message.
    static func message(_ command: String, state: DecisionState, language: AnswerLanguage, now: Date) -> String {
        """
        State: \(state.json(now: now).text)
        Reply in: \(language.answering(command).instruction)
        Command: \(JSON.string(command).text)
        """
    }

    static func plan(from reply: String, for command: String, state: DecisionState, language: AnswerLanguage, now: Date = Date()) throws -> Plan {
        guard let data = BackupModel.object(in: reply), let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let calls = fields["calls"] as? [Any] else { throw VoxError.invalidReply }
        let context = Context(command: command, state: state, language: language.answering(command), now: now, isOnly: calls.count == 1)
        let understood = calls.compactMap { call in (try? JSONSerialization.data(withJSONObject: ["call": call])).flatMap(context.action) }
        var actions: [Action] = [], missed = calls.count - understood.count
        // The same steps as `Router.plan`.
        for action in MediaPlayer.assign(to: understood, in: command) where !actions.contains(action) {
            if actions.count < Plan.limit { actions.append(action) } else { missed += 1 }
        }
        guard !actions.isEmpty else { throw VoxError.invalidReply }
        return Plan(actions: actions, missed: missed)
    }
}

/// Turns one call into an action. Nil if any part of it is wrong, so nothing runs on a half-valid reply.
private struct Context {
    let command: String, state: DecisionState, language: AnswerLanguage, now: Date
    /// The command has only this one request.
    let isOnly: Bool

    private struct Call: Decodable {
        struct Arguments: Decodable {
            let name, address, command, query, `where`, site, text, type, modified, size, agent, project, task, word, question: String?
            let continues: Bool?
        }
        let tool: String
        let args: Arguments
    }

    func action(_ data: Data) -> Action? {
        guard let call = try? JSONDecoder().decode([String: Call].self, from: data)["call"] else { return nil }
        let args = call.args
        func text(_ value: String?) -> String? {
            let value = value?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        // An agent Vox does not know makes the call wrong. No agent is fine.
        var agent: CodingAgent?
        if let named = text(args.agent) {
            guard let known = CodingAgent(spoken: named) else { return nil }
            agent = known
        }
        switch call.tool {
        case "open_app": return text(args.name).map { .openApp(name: $0) }
        case "control_media":
            // The agent is not asked which player. `MediaPlayer.assign` works it out from the command.
            let commands: [String: MediaCommand] = ["pause": .pause, "resume": .resume, "next": .next, "previous": .previous]
            return args.command.flatMap { commands[$0] }.map { .media($0, on: nil) }
        case "play": return text(args.query).flatMap { play($0, on: text(args.where)) }
        case "open_search":
            guard let query = text(args.query) else { return nil }
            guard let site = text(args.site)?.lowercased(), site != "google" else { return .webSearch(query: query) }
            // "maps" is how the agent names Google Maps.
            guard let known = site == "maps" ? .maps : Site.named(site), known.canSearch else { return .webSearch(query: "\(query) \(site)") }
            return .siteSearch(known, query: query)
        case "open_site":
            let name = text(args.name), address = text(args.address)
            guard name != nil || address != nil else { return nil }
            return Site.chosen(name: name, address: address, saidIn: command).map { .openSite($0) } ?? .webSearch(query: name ?? address!)
        case "look_up": return text(args.query).map { .lookUp(query: $0) }
        case "answer": return text(args.text).map { .answer(text: $0, language: answerTag) }
        case "find_files":
            let day = args.modified?.lowercased()
            return text(args.query).map { .findFile(query: $0, type: text(args.type), modified: day == "today" || day == "yesterday" ? day : nil) }
        case "work", "use_mac":
            guard let size = args.size.map(JobSize.init) ?? .small, size != .lookUp else { return nil }
            if call.tool == "use_mac" {
                return .work(.init(task: task(text(args.task)), size: size, agent: agent, continues: args.continues == true && state.latestTask?.project?.isMac == true, isOnMac: true))
            }
            let project = text(args.project)
            return .work(.init(task: task(text(args.task)), size: size, agent: agent, project: project, continues: continues(args.continues == true, agent, project)))
        case "task_control": return args.command.flatMap(TaskCommand.init).map { .controlTask($0, agent) }
        case "save_for_later": return text(args.text).map { .saveForLater($0) }
        case "remember_word": return text(args.word).flatMap { Word($0) }.map { .rememberWord($0) }
        case "see_screen": return .lookAtScreen
        case "ask_user": return text(args.question).map { .askUser(question: $0) }
        default: return nil
        }
    }

    /// Nil when the user's own language decides. `Voice` then goes by the script.
    private var answerTag: String? { language.tag ?? (AnswerLanguage.isEnglish(command) ? "en-IN" : nil) }

    private func play(_ query: String, on place: String?) -> Action? {
        let hasSpotify = state.apps.exact("Spotify") != nil
        let namesSpotify = Router.mentionsSpotify(command), namesYouTube = Router.mentionsYouTube(command)
        let onYouTube: Bool
        switch place?.lowercased() {
        case "youtube": onYouTube = true
        // The user's own word counts for more, if there is no other request it could belong to.
        case "spotify": onYouTube = !hasSpotify || isOnly && namesYouTube && !namesSpotify
        case nil: onYouTube = !hasSpotify || (namesYouTube && !namesSpotify) || Self.isVideo(command)
        default: return nil
        }
        return onYouTube ? .siteSearch(.youtube, query: query) : .playOnSpotify(query: query)
    }

    private static func isVideo(_ command: String) -> Bool {
        !["video", "trailer", "tutorial", "episode", "वीडियो", "ट्रेलर", "வீடியோ", "டிரெய்லர்", "వీడియో", "ভিডিও"].allSatisfy { !command.lowercased().contains($0) }
    }

    /// The user's own words. The agent copies them only when the command also asks for something else, and what it
    /// changed on the way is not used.
    private func task(_ copied: String?) -> String {
        guard !isOnly, let copied else { return command }
        let said = " " + ExactCommands.words(command).joined(separator: " ") + " "
        return said.contains(" " + ExactCommands.words(copied).joined(separator: " ") + " ") ? copied : command
    }

    /// Naming another agent or project starts a new task. Naming nothing soon after a task continues it.
    private func continues(_ said: Bool, _ agent: CodingAgent?, _ project: String?) -> Bool {
        guard let latest = state.latestTask, let folder = latest.project else { return false }
        if let agent, agent != latest.agent { return false }
        if let project, AppIndex.normalize(project) != AppIndex.normalize(folder.name) { return false }
        if said { return true }
        guard !folder.isMac, agent == nil, project == nil, !latest.isActive, let ended = latest.ended else { return false }
        return now.timeIntervalSince(ended) < 600
    }
}

private extension CodingAgent {
    init?(spoken name: String) {
        switch AppIndex.normalize(name) {
        case "claude", "claudecode": self = .claude
        case "codex", "openaicodex": self = .codex
        case "opencode": self = .openCode
        default: return nil
        }
    }
}
