import Foundation

typealias CodexSession = RPCSession<CodexDialect>

extension CodexSession {
    static func open(_ job: AgentJob) async throws -> CodexSession {
        guard let folder = job.project?.folder, job.size != .lookUp else { throw AgentFailure.other("Codex needs a folder") }
        // It likes to edit with `sed` and to chain commands, and then the user must click to approve one long command.
        let instructions = (job.size == .small ? AgentPrompt.small(Project(folder: folder)) : try AgentPrompt.big(Project(folder: folder), instructions: "AGENTS.md"))
            + " Always edit files with apply_patch, never with shell commands. Run each shell command on its own, as the user approves them one by one."
        return try await open(.codex, arguments(folder), folder: folder) { session in
            _ = try await session.call("initialize", ["clientInfo": ["name": "vox", "version": "1"], "capabilities": ["experimentalApi": true]])
            try session.notify("initialized")
            var model = job.model
            if model == nil, job.size == .small {
                let models = try await session.call("model/list", .object([])).fields["data"] as? [[String: Any]] ?? []
                model = CodingAgent.codex.fastest(of: models.compactMap { $0["id"] as? String })
            }
            let config = try await session.call("config/read", ["cwd": .string(folder.path)]).fields["config"] as? [String: Any]
            let servers = (config?["mcp_servers"] as? [String: Any] ?? [:]).keys.sorted()
            var thread: [(String, JSON)] = [
                ("cwd", .string(folder.path)), ("sandbox", "workspace-write"), ("approvalPolicy", "untrusted"), ("approvalsReviewer", "user"),
                ("developerInstructions", .string(instructions)), ("config", ["mcp_servers": .object(servers.map { ($0, ["enabled": false]) })]),
            ]
            if let model { thread.append(("model", .string(model))) }
            if let id = job.sessionID { thread.append(("threadId", .string(id))) }
            let started = try await session.call(job.sessionID == nil ? "thread/start" : "thread/resume", .object(thread)).fields
            guard let id = (started["thread"] as? [String: Any])?["id"] as? String else { throw AgentFailure.other("Codex didn't start") }
            // A company's settings can override these, and then Vox could not keep its word.
            guard started["approvalPolicy"] as? String == "untrusted", started["approvalsReviewer"] as? String == "user" else { throw AgentFailure.other("Codex's settings don't let Vox ask before commands") }
            return (CodexDialect(thread: id, folder: folder.path, isSmall: job.size == .small), id)
        }
    }

    /// Without these, the user's or the project's own Codex settings could allow more than Vox does. Tested on 24 Dec: only the
    /// commands the user chose to always allow in Codex itself still run without a question, as nothing turns those off.
    static func arguments(_ folder: URL) -> [String] {
        let trust = trustKeys(folder).map { "\(toml($0))={trust_level=\"untrusted\"}" }.joined(separator: ",")
        return ["app-server", "-c", "projects={\(trust)}", "-c", "web_search=\"disabled\"", "-c", "notify=[]"]
            // Questions about an account need it, and Vox has already allowed the command. In a project, Codex asks for it separately.
            + (Project(folder: folder).isMac ? ["-c", "sandbox_workspace_write.network_access=true"] : [])
            + ["apps", "plugins", "hooks", "multi_agent", "goals"].flatMap { ["--disable", $0] }
    }

    /// The project and the folders above it, up to its repository. Codex would otherwise note in its settings that the user trusts it.
    private static func trustKeys(_ folder: URL) -> [String] {
        let real = realpath(folder.path, nil).map { path in defer { free(path) }; return String(cString: path) }
        var keys: [String] = []
        for start in [folder.path, real].compactMap(\.self) where !keys.contains(start) {
            var url = URL(filePath: start), above = [start]
            while !FileManager.default.fileExists(atPath: url.appending(path: ".git").path), url.path != "/" {
                url.deleteLastPathComponent()
                above.append(url.path)
            }
            // Not in a repository.
            keys += url.path == "/" ? [start] : above
        }
        return keys
    }

    private static func toml(_ text: String) -> String {
        "\"" + text.unicodeScalars.map { $0 == "\"" || $0 == "\\" ? "\\\($0)" : $0.value < 32 || $0.value == 127 ? String(format: "\\u%04X", $0.value) : String($0) }.joined() + "\""
    }
}

struct CodexDialect: AgentDialect {
    private typealias Object = [String: Any]
    let thread: String, folder: String, isSmall: Bool
    private(set) var failure: AgentFailure?
    private var questions = RPCQuestions()
    /// The files each change touches. The question about it does not say.
    private var changes: [String: [String]] = [:]
    /// Commands the user allowed, by step.
    private var allowed: [String: String] = [:]
    private var commands: [String: String] = [:]
    private var turn: String?
    private var tokens = TokenUse(input: 0, output: 0)

    init(thread: String, folder: String, isSmall: Bool = false) {
        self.thread = thread
        self.folder = folder
        self.isSmall = isSmall
    }

    mutating func prompt(_ text: String) -> RPCCall {
        failure = nil
        turn = nil
        tokens = TokenUse(input: 0, output: 0)
        var params: [(String, JSON)] = [("threadId", .string(thread)), ("input", [["type": "text", "text": .string(text)]])]
        if isSmall { params.append(("effort", "low")) }
        return RPCCall(method: "turn/start", params: .object(params))
    }

    mutating func receive(_ message: [String: Any]) -> RPCStep {
        let params = message["params"] as? Object ?? [:]
        guard let method = message["method"] as? String else {
            // The reply to `turn/start`. A later one is about a message sent along with a no, which can come too late to matter.
            guard turn == nil else { return RPCStep() }
            if let error = message["error"] { return RPCStep(events: [.finished(.failed(AgentFailure(rpc: error)), nil)]) }
            turn = ((message["result"] as? Object)?["turn"] as? Object)?["id"] as? String
            return RPCStep()
        }
        if let id = message["id"].flatMap(JSON.init(parsed:)) { return asked(method, id, params) }
        switch method {
        case "serverRequest/resolved":
            return RPCStep(events: params["requestId"].flatMap(JSON.init(parsed:)).map { questions.withdraw($0) } ?? [])
        case "item/started", "item/completed":
            guard let item = params["item"] as? Object else { return RPCStep() }
            return RPCStep(events: self.item(item, isDone: method == "item/completed"))
        case "thread/tokenUsage/updated":
            guard params["turnId"] as? String == turn, let last = (params["tokenUsage"] as? Object)?["last"] as? Object else { return RPCStep() }
            tokens.input += last["inputTokens"] as? Int ?? 0
            tokens.output += last["outputTokens"] as? Int ?? 0
            return RPCStep()
        case "error":
            if params["willRetry"] as? Bool != true, let error = params["error"] as? Object { failure = Self.failure(error) }
            return RPCStep()
        case "turn/completed":
            guard let turn = params["turn"] as? Object, self.turn == nil || turn["id"] as? String == self.turn else { return RPCStep() }
            let outcome: AgentOutcome = switch turn["status"] as? String {
            case "completed": .done
            case "interrupted": .stopped
            default: .failed((turn["error"] as? Object).map(Self.failure) ?? failure ?? .other("Codex failed"))
            }
            return RPCStep(events: [.finished(outcome, tokens.input + tokens.output > 0 ? tokens : nil)])
        default: return RPCStep()
        }
    }

    private mutating func asked(_ method: String, _ id: JSON, _ params: Object) -> RPCStep {
        let item = params["itemId"] as? String ?? "", reason = params["reason"] as? String
        func isSet(_ key: String) -> Bool { params[key].map { !($0 is NSNull) } ?? false }
        switch method {
        case "item/commandExecution/requestApproval":
            let kind: PermissionRequest.Kind
            if let network = params["networkApprovalContext"] as? Object {
                kind = .network(network["host"] as? String ?? JSON(parsed: network)?.text ?? "")
            } else if let command = params["command"] as? String, params["kind"] as? String ?? "command" == "command", !isSet("additionalPermissions") {
                // The sandbox stopped a command the user already said yes to. It is the same command, so do not ask twice.
                if isSet("approvalId"), allowed[item] == command { return RPCStep(replies: [RPCStep.reply(id, ["decision": "accept"])]) }
                commands[item] = command
                kind = .command(Self.script(command), in: params["cwd"] as? String, project: folder)
            } else {
                // Typing into a running command, or more access than the command needs.
                kind = .other(tool: params["kind"] as? String ?? "command", input: params["command"] as? String ?? JSON(parsed: params)?.text ?? "")
            }
            return RPCStep(events: questions.ask(id, item: item, [kind], reason: reason))
        case "item/fileChange/requestApproval":
            let paths = (changes[item] ?? []) + [params["grantRoot"] as? String].compactMap(\.self)
            return RPCStep(events: questions.ask(id, item: item, paths.isEmpty ? [.other(tool: "edit", input: reason ?? "")] : paths.map { .edit(path: $0) }, reason: reason))
        default: return RPCStep(replies: [RPCStep.refusal(id)])
        }
    }

    mutating func answer(_ request: PermissionRequest, _ decision: PermissionDecision) -> RPCStep? {
        guard let (group, isAllowed, withdrawn) = questions.answer(request, decision) else { return nil }
        guard let isAllowed else { return RPCStep() }
        if isAllowed, case .command = request.kind { allowed[group.item] = commands[group.item] }
        var step = RPCStep(events: withdrawn, replies: [RPCStep.reply(group.id, ["decision": isAllowed ? "accept" : "decline"])])
        // Codex takes no reason with a no, so tell it separately.
        if case .deny(let message) = decision, let turn {
            step.next = RPCCall(method: "turn/steer", params: ["threadId": .string(thread), "expectedTurnId": .string(turn), "input": [["type": "text", "text": .string(message)]]])
        }
        return step
    }

    private mutating func item(_ item: Object, isDone: Bool) -> [AgentEvent] {
        let id = item["id"] as? String ?? ""
        switch item["type"] as? String {
        case "agentMessage":
            guard isDone, let text = item["text"] as? String, !text.isEmpty else { return [] }
            return [.message(text)]
        case "reasoning": return isDone ? [] : [.activity(.thinking)]
        case "webSearch": return isDone ? [] : [.activity(.searchingWeb(item["query"] as? String ?? ""))]
        case "fileChange":
            let paths = (item["changes"] as? [Object] ?? []).flatMap { [$0["path"], ($0["kind"] as? Object)?["move_path"]].compactMap { $0 as? String } }
            changes[id] = paths
            // Only once it is done, as the user may say no.
            return isDone && item["status"] as? String == "completed" ? paths.map { .activity(.editing(inProject($0))) } : []
        case "commandExecution":
            guard !isDone, let command = item["command"] as? String else { return [] }
            let actions = item["commandActions"] as? [Object] ?? []
            if actions.count == 1, let path = actions[0]["path"] as? String, actions[0]["type"] as? String == "read" { return [.activity(.reading(inProject(path)))] }
            if actions.count == 1, let query = actions[0]["query"] as? String { return [.activity(.searching(query))] }
            return [.activity(.running(Self.script(command)))]
        default: return []
        }
    }

    private func inProject(_ path: String) -> String { path.hasPrefix(folder + "/") ? String(path.dropFirst(folder.count + 1)) : path }

    private static func failure(_ error: Object) -> AgentFailure {
        let text = error["message"] as? String ?? "Codex failed"
        switch error["codexErrorInfo"] as? String {
        case "unauthorized": return .notSignedIn
        case let info? where info.hasSuffix("LimitExceeded"): return .limitReached
        default: return AgentFailure(text: text) ?? .other(text)
        }
    }

    /// Codex wraps each command, as in `/bin/zsh -lc 'git status'`. This is what is inside. Anything else is left as it is.
    static func script(_ command: String) -> String {
        guard let words = words(command), words.count == 3, ["zsh", "bash", "sh"].contains((words[0] as NSString).lastPathComponent), ["-lc", "-c"].contains(words[1]) else { return command }
        return words[2]
    }

    /// Splits as a shell does. Nil if that needs more than quotes and backslashes.
    private static func words(_ command: String) -> [String]? {
        var words: [String] = [], word: String?, input = command.unicodeScalars[...]
        while let c = input.popFirst() {
            switch c {
            case " ":
                if let done = word { words.append(done) }
                word = nil
            case "'":
                guard let end = input.firstIndex(of: "'") else { return nil }
                word = (word ?? "") + String(input[..<end])
                input = input[input.index(after: end)...]
            case "\"":
                var text = "", closed = false
                while let c = input.popFirst() {
                    if c == "\"" { closed = true; break }
                    guard c == "\\" else {
                        if c == "$" || c == "`" { return nil }
                        text.unicodeScalars.append(c)
                        continue
                    }
                    guard let next = input.popFirst() else { return nil }
                    if !"\"\\$`".unicodeScalars.contains(next) { text += "\\" }
                    text.unicodeScalars.append(next)
                }
                guard closed else { return nil }
                word = (word ?? "") + text
            case "\\":
                guard let next = input.popFirst(), next != "\n" else { return nil }
                word = (word ?? "") + String(next)
            default:
                guard !"\n\t;&|<>(){}$`*?[]#~!".unicodeScalars.contains(c) else { return nil }
                word = (word ?? "") + String(c)
            }
        }
        return word.map { words + [$0] } ?? words
    }
}
