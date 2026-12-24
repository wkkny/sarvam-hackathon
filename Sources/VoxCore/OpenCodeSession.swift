import Foundation

typealias OpenCodeSession = RPCSession<OpenCodeDialect>

extension OpenCodeSession {
    private static let mode = "vox-task"

    static func open(_ job: AgentJob) async throws -> OpenCodeSession {
        guard let folder = job.project?.folder, job.size != .lookUp else { throw AgentFailure.other("OpenCode needs a folder") }
        // The project's own settings could allow more than Vox does, and its plugins would run without a question.
        let environment = ["OPENCODE_CONFIG_CONTENT": config(job, folder: folder).text, "OPENCODE_DISABLE_PROJECT_CONFIG": "1"]
        return try await open(.openCode, ["acp"], environment: environment, folder: folder) { session in
            _ = try await session.call("initialize", ["protocolVersion": 1, "clientCapabilities": .object([])])
            var place: [(String, JSON)] = [("cwd", .string(folder.path)), ("mcpServers", [])]
            if let id = job.sessionID { place.append(("sessionId", .string(id))) }
            let opened = try await session.call(job.sessionID == nil ? "session/new" : "session/resume", .object(place))
            guard let id = opened.fields["sessionId"] as? String ?? job.sessionID else { throw AgentFailure.other("OpenCode didn't start") }

            var options = Options(opened)
            func set(_ option: String, _ value: String) async throws {
                guard options.current(option) != value else { return }
                let changed = Options(try await session.call("session/set_config_option", ["sessionId": .string(id), "configId": .string(option), "value": .string(value)]))
                if !changed.isEmpty { options = changed }
            }
            // The limits are in this mode, so without it nothing may start.
            try await set("mode", mode)
            guard options.current("mode") == mode else { throw AgentFailure.other("OpenCode's settings don't let Vox ask before commands") }
            if let model = job.model ?? (job.size == .small ? CodingAgent.openCode.fastest(of: options.values("model")) : nil) { try await set("model", model) }
            if job.size == .small, options.values("effort").contains("low") { try await set("effort", "low") }
            return (OpenCodeDialect(session: id, folder: folder.path, note: job.size == .big ? AgentPrompt.note(Project(folder: folder)) : nil), id)
        }
    }

    private struct Options {
        private let list: [(id: String, current: String?, values: [String])]
        init(_ reply: RPCReply) {
            list = (reply.fields["configOptions"] as? [[String: Any]] ?? []).compactMap { option in
                guard let id = option["id"] as? String else { return nil }
                return (id, option["currentValue"] as? String, (option["options"] as? [[String: Any]] ?? []).compactMap { $0["value"] as? String })
            }
        }
        var isEmpty: Bool { list.isEmpty }
        func current(_ id: String) -> String? { list.first { $0.id == id }?.current }
        func values(_ id: String) -> [String] { list.first { $0.id == id }?.values ?? [] }
    }

    /// OpenCode asks about everything, and Vox answers by its own rules. The last rule that fits wins, and a mode's rules come after
    /// the user's own, so theirs cannot allow more.
    static func config(_ job: AgentJob, folder: URL) -> JSON {
        let rules: JSON = .object([("*", "deny")] + ["read", "glob", "grep", "list", "edit", "write", "bash", "shell", "external_directory"].map { ($0, "ask") })
        var agent: [(String, JSON)] = [("mode", "primary"), ("permission", rules)]
        if job.size == .small { agent.append(("prompt", .string(AgentPrompt.small(Project(folder: folder))))) }
        var config: [(String, JSON)] = [("share", "disabled"), ("default_agent", .string(mode)), ("permission", rules), ("agent", .object([(mode, .object(agent))]))]
        if job.size == .big, let file = AgentPrompt.instructions("AGENTS.md", in: folder) { config.append(("instructions", [.string(file.path)])) }
        return .object(config)
    }
}

struct OpenCodeDialect: AgentDialect {
    private typealias Object = [String: Any]
    let session: String, folder: String, note: String?
    let failure: AgentFailure? = nil
    private var questions = RPCQuestions()
    /// Arrives in pieces.
    private var message = (id: "", text: "")
    private var tools: [String: (kind: String, paths: [String])] = [:]
    private var refused: [String] = []
    private var isThinking = false
    private var tokens = TokenUse(input: 0, output: 0)

    init(session: String, folder: String, note: String? = nil) {
        self.session = session
        self.folder = folder
        self.note = note
    }

    mutating func prompt(_ text: String) -> RPCCall {
        tokens = TokenUse(input: 0, output: 0)
        return call(text + (note.map { "\n\n" + $0 } ?? ""))
    }

    private func call(_ text: String) -> RPCCall {
        RPCCall(method: "session/prompt", params: ["sessionId": .string(session), "prompt": [["type": "text", "text": .string(text)]]])
    }

    mutating func receive(_ message: [String: Any]) -> RPCStep {
        let params = message["params"] as? Object ?? [:]
        switch message["method"] as? String {
        case nil: return finished(message)
        case "session/update"?:
            guard params["sessionId"] as? String == session, let update = params["update"] as? Object else { return RPCStep() }
            return RPCStep(events: self.update(update))
        case let method?:
            guard let id = message["id"].flatMap(JSON.init(parsed:)) else { return RPCStep() }
            guard method == "session/request_permission", let tool = params["toolCall"] as? Object else { return RPCStep(replies: [RPCStep.refusal(id)]) }
            let input = tool["rawInput"] as? Object ?? [:]
            return RPCStep(events: flush() + questions.ask(id, item: tool["title"] as? String ?? "", kinds(tool, input), reason: input["description"] as? String))
        }
    }

    private mutating func finished(_ message: Object) -> RPCStep {
        if let error = message["error"] { return RPCStep(events: flush() + [.finished(.failed(AgentFailure(rpc: error)), nil)]) }
        let result = message["result"] as? Object ?? [:], usage = result["usage"] as? Object ?? [:]
        tokens.input += ["inputTokens", "cachedReadTokens", "cachedWriteTokens"].reduce(0) { $0 + (usage[$1] as? Int ?? 0) }
        tokens.output += ["outputTokens", "thoughtTokens"].reduce(0) { $0 + (usage[$1] as? Int ?? 0) }
        let reason = result["stopReason"] as? String
        // A no ends OpenCode's turn before it hears why.
        if reason == "cancelled", !refused.isEmpty {
            defer { refused = [] }
            return RPCStep(events: flush(), next: call("I did not allow this: \(refused.joined(separator: "; ")). Do not do it another way. Carry on without it, or say in a sentence what is left."))
        }
        refused = []
        let outcome: AgentOutcome = switch reason {
        case "end_turn": .done
        case "cancelled": .stopped
        default: .failed(.other("OpenCode stopped: \(reason ?? "no reason given")"))
        }
        return RPCStep(events: flush() + [.finished(outcome, tokens.input + tokens.output > 0 ? tokens : nil)])
    }

    mutating func answer(_ request: PermissionRequest, _ decision: PermissionDecision) -> RPCStep? {
        guard let (group, isAllowed, withdrawn) = questions.answer(request, decision) else { return nil }
        guard let isAllowed else { return RPCStep() }
        if case .deny(let message) = decision { refused.append("\(group.item) (\(message))") }
        // The IDs OpenCode offers for "Allow once" and "Reject".
        return RPCStep(events: withdrawn, replies: [RPCStep.reply(group.id, ["outcome": ["outcome": "selected", "optionId": isAllowed ? "once" : "reject"]])])
    }

    private mutating func update(_ update: Object) -> [AgentEvent] {
        let kind = update["sessionUpdate"] as? String
        if kind != "agent_thought_chunk" { isThinking = false }
        switch kind {
        case "agent_message_chunk":
            let id = update["messageId"] as? String ?? "", before = id == message.id ? [] : flush()
            message = (id, message.text + ((update["content"] as? Object)?["text"] as? String ?? ""))
            return before
        case "agent_thought_chunk":
            defer { isThinking = true }
            return flush() + (isThinking ? [] : [.activity(.thinking)])
        case "tool_call", "tool_call_update":
            let id = update["toolCallId"] as? String ?? "", input = update["rawInput"] as? Object ?? [:], status = update["status"] as? String
            var tool = tools[id] ?? ("", [])
            if let kind = update["kind"] as? String { tool.kind = kind }
            let paths = self.paths(update, input)
            if !paths.isEmpty { tool.paths = paths }
            tools[id] = tool
            let before = flush()
            switch tool.kind {
            // Only once it is done, as the user may say no.
            case "edit": return before + (status == "completed" ? tool.paths.map { .activity(.editing(inProject($0))) } : [])
            case _ where status != "in_progress": return before
            case "read": return before + tool.paths.prefix(1).map { .activity(.reading(inProject($0))) }
            case "search": return before + [.activity(.searching(input["pattern"] as? String ?? ""))]
            case "execute": return before + [.activity(.running(input["command"] as? String ?? ""))]
            default: return before
            }
        default: return []
        }
    }

    private mutating func flush() -> [AgentEvent] {
        defer { message = ("", "") }
        let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? [] : [.message(text)]
    }

    /// In full, so that the same file is not named twice.
    private func paths(_ tool: Object, _ input: Object) -> [String] {
        let named = ["path", "filePath"].compactMap { input[$0] as? String }
        let places = ((tool["locations"] as? [Object] ?? []) + (tool["content"] as? [Object] ?? [])).compactMap { $0["path"] as? String }
        return (named + places).map { $0.hasPrefix("/") ? $0 : folder + "/" + $0 }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private func kinds(_ tool: Object, _ input: Object) -> [PermissionRequest.Kind] {
        let paths = self.paths(tool, input)
        switch tool["kind"] as? String {
        case "execute":
            guard let command = input["command"] as? String else { break }
            return [.command(command, in: input["workdir"] as? String ?? input["cwd"] as? String, project: folder)]
        case "read" where !paths.isEmpty: return paths.map { .read(path: $0) }
        case "edit" where !paths.isEmpty: return paths.map { .edit(path: $0) }
        case "search":
            // A pattern can lead out of the folder too.
            let pattern = input["pattern"] as? String ?? ""
            guard tool["name"] as? String == "grep" || !(pattern.hasPrefix("/") || pattern.contains("..")) else { break }
            return (paths.isEmpty ? [folder] : paths).map { .read(path: $0) }
        default: break
        }
        return [.other(tool: tool["name"] as? String ?? tool["title"] as? String ?? "", input: JSON(parsed: input)?.text ?? "")]
    }

    private func inProject(_ path: String) -> String { path.hasPrefix(folder + "/") ? String(path.dropFirst(folder.count + 1)) : path }
}
