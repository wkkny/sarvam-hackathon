import Foundation

actor ClaudeSession: AgentSession {
    nonisolated let events: AsyncStream<AgentEvent>
    private let feed: AsyncStream<AgentEvent>.Continuation
    private let process: LineProcess
    private let temporary: URL?
    private var turn: ClaudeTurn?
    private var closed = false

    static func open(_ job: AgentJob) async throws -> ClaudeSession {
        guard let command = await CodingAgent.claude.find() else { throw AgentFailure.notInstalled }
        let temporary = job.size == .lookUp ? FileManager.default.temporaryDirectory.appending(path: UUID().uuidString) : nil
        guard let folder = temporary ?? job.project?.folder else { throw AgentFailure.other("Choose a project first") }
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = await CodingAgent.folders.value.joined(separator: ":")
        do {
            if let temporary { try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false) }
            let process = try LineProcess(command, try arguments(job, folder: folder), environment: environment, folder: folder)
            let session = ClaudeSession(process, temporary: temporary)
            Task { [weak session, lines = process.lines] in
                for await line in lines { await session?.receive(line) }
                await session?.close(.failed(.quit))
            }
            return session
        } catch {
            if let temporary { try? FileManager.default.removeItem(at: temporary) }
            throw AgentFailure.other(error.localizedDescription)
        }
    }

    static func arguments(_ job: AgentJob, folder: URL) throws -> [String] {
        // acceptEdits can approve some shell commands itself. Route all Bash calls through Vox.
        var args = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                    "--strict-mcp-config", "--setting-sources", "", "--disable-slash-commands", "--safe-mode",
                    "--permission-mode", "acceptEdits", "--permission-prompt-tool", "stdio", "--settings", #"{"permissions":{"ask":["Bash"]}}"#]
        let note = "The request was spoken, so words may be misheard. Work only in this folder. Finish with one or two plain sentences on what changed and what is left."
        if job.size != .lookUp { args += ["--tools", "Read,Glob,Grep,Edit,Write,Bash"] }
        switch job.size {
        case .big:
            if let model = job.model { args += ["--model", model] }
            // Safe mode disables automatic project instructions along with plugins and hooks.
            let file = folder.appending(path: "CLAUDE.md")
            let instructions = (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true ? try String(contentsOf: file, encoding: .utf8) : ""
            args += ["--append-system-prompt", instructions.isEmpty ? note : "Project CLAUDE.md:\n\(instructions)\n\n\(note)"]
        case .small, .lookUp:
            // Haiku takes about 7 s to look something up, against 10 s or more for Sonnet. The search itself takes 4 s.
            args += ["--model", job.model ?? (job.size == .lookUp ? "haiku" : "sonnet"), "--effort", "low"]
            if job.size == .lookUp {
                args += ["--tools", "WebSearch", "--allowedTools", "WebSearch", "--system-prompt", "Search the web once for a current answer, then answer from the results. If they do not settle it, say that in a few words. Give only the answer in one or two short spoken sentences. No links, Markdown, sources, or commentary on the search or tool instructions."]
            } else {
                args += ["--system-prompt", """
                    You are Vox, a coding assistant the user talks to. The request was spoken, so words may be misheard. Work only in this folder. Use few tool calls, in parallel when possible. \
                    Your last message is read aloud: at most two short sentences that answer exactly what was asked, in plain words with no Markdown. Leave out anything extra you noticed.
                    """]
            }
        }
        if let id = job.sessionID { args += ["--resume", id] }
        return args
    }

    private init(_ process: LineProcess, temporary: URL?) {
        self.process = process
        self.temporary = temporary
        (events, feed) = AsyncStream.makeStream()
    }

    func send(_ prompt: String) throws {
        guard !closed, process.isRunning else { throw AgentFailure.quit }
        guard turn == nil else { throw AgentFailure.other("Claude is already working") }
        turn = ClaudeTurn(lookUp: temporary != nil)
        try write(["type": "user", "message": ["role": "user", "content": .string(prompt)]])
    }

    func answer(_ request: PermissionRequest, _ decision: PermissionDecision) throws {
        guard let reply = turn?.answer(request, decision) else { throw AgentFailure.other("No matching permission request") }
        try write(reply)
    }

    /// Claude waits for a reply to every request, so one Vox cannot read gets a no.
    static func refusal(of line: Data) -> JSON? {
        guard let item = try? JSONSerialization.jsonObject(with: line) as? [String: Any], item["type"] as? String == "control_request", let id = item["request_id"] as? String else { return nil }
        return ["type": "control_response", "response": ["subtype": "error", "request_id": .string(id), "error": "Vox can't show this request to the user"]]
    }

    private func write(_ message: JSON) throws {
        do { try process.send(message) }
        catch { close(.failed(.quit)); throw AgentFailure.quit }
    }

    private func receive(_ line: Data) {
        // A broken character must not lose a whole message.
        let line = Data(String(decoding: line, as: UTF8.self).utf8)
        guard let updates = turn?.receive(line) else { return }
        if updates.isEmpty, let refusal = Self.refusal(of: line) { try? write(refusal) }
        for event in updates {
            if case .finished = event { turn = nil }
            feed.yield(event)
        }
    }

    func stop() { close(.stopped) }

    private func close(_ outcome: AgentOutcome) {
        guard !closed else { return }
        closed = true
        process.stop()
        if let event = turn?.end(outcome) { feed.yield(event) }
        turn = nil
        feed.finish()
    }

    deinit {
        process.stop()
        feed.finish()
        if let temporary { try? FileManager.default.removeItem(at: temporary) }
    }
}

struct ClaudeTurn {
    private typealias Object = [String: Any]
    private let lookUp: Bool
    private var folder = ""
    private var pending: [String: (PermissionRequest, JSON)] = [:]
    private var finished = false
    private var failure: AgentFailure?
    private var lastMessage: String?

    init(lookUp: Bool = false) { self.lookUp = lookUp }

    private func message(_ text: String) -> String {
        guard lookUp else { return text }
        var sentences: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, stop in
            if let sentence { sentences.append(sentence.trimmingCharacters(in: .whitespacesAndNewlines)) }
            if sentences.count == 2 { stop = true }
        }
        return sentences.isEmpty ? text : sentences.joined(separator: " ")
    }

    mutating func end(_ outcome: AgentOutcome, tokens: TokenUse? = nil) -> AgentEvent? {
        guard !finished else { return nil }
        finished = true
        return .finished(outcome == .failed(.quit) ? failure.map { .failed($0) } ?? outcome : outcome, tokens)
    }

    mutating func receive(_ line: Data) -> [AgentEvent] {
        guard !finished, let item = try? JSONSerialization.jsonObject(with: line) as? Object else { return [] }
        switch item["type"] as? String {
        case "system":
            guard item["subtype"] as? String == "init", let id = item["session_id"] as? String else { return [] }
            if let cwd = item["cwd"] as? String { folder = cwd + "/" }
            return [.started(sessionID: id)]
        case "assistant":
            guard let message = item["message"] as? Object, let content = message["content"] as? [Object] else { return [] }
            if let error = item["error"] as? String { failure = Self.error(error) }
            return content.compactMap { block in
                switch block["type"] as? String {
                case "thinking": return .activity(.thinking)
                case "text":
                    guard let text = block["text"] as? String else { return nil }
                    lastMessage = text
                    return .message(self.message(text))
                case "tool_use":
                    guard let name = block["name"] as? String, let input = block["input"] as? Object else { return nil }
                    return activity(name, input).map(AgentEvent.activity)
                default: return nil
                }
            }
        case "control_request":
            guard let id = item["request_id"] as? String, let request = item["request"] as? Object,
                  request["subtype"] as? String == "can_use_tool", let name = request["tool_name"] as? String,
                  let input = request["input"] as? Object, let original = JSON(claude: input) else { return [] }
            let question = PermissionRequest(id: id, kind: permission(name, input, original), reason: input["description"] as? String)
            pending[id] = (question, original)
            return [.needsPermission(question)]
        case "control_cancel_request":
            guard let id = item["request_id"] as? String, pending.removeValue(forKey: id) != nil else { return [] }
            return [.withdrawn(id)]
        case "result":
            let result = item["result"] as? String
            let errors = (item["errors"] as? [String])?.joined(separator: "\n")
            let tokens = (item["usage"] as? Object).map { usage in
                func count(_ key: String) -> Int { usage[key] as? Int ?? 0 }
                return TokenUse(input: count("input_tokens") + count("cache_read_input_tokens") + count("cache_creation_input_tokens"), output: count("output_tokens"))
            }
            var events: [AgentEvent] = []
            let outcome: AgentOutcome
            if item["is_error"] as? Bool == true || (item["subtype"] as? String)?.hasPrefix("error") == true {
                let text = [errors, result, lastMessage].compactMap { $0 }.first { !$0.isEmpty } ?? "Claude failed"
                outcome = .failed(Self.error(text) ?? failure ?? .other(text))
            } else {
                if let result, !result.isEmpty, result != lastMessage { events.append(.message(message(result))) }
                outcome = .done
            }
            if let event = end(outcome, tokens: tokens) { events.append(event) }
            return events
        default: return []
        }
    }

    mutating func answer(_ request: PermissionRequest, _ decision: PermissionDecision) -> JSON? {
        guard !finished, let (question, input) = pending[request.id], question == request else { return nil }
        pending[request.id] = nil
        let reply: JSON = switch decision {
        case .allow: ["behavior": "allow", "updatedInput": input]
        case .deny(let message): ["behavior": "deny", "message": .string(message)]
        }
        return ["type": "control_response", "response": ["subtype": "success", "request_id": .string(request.id), "response": reply]]
    }

    private static func error(_ text: String) -> AgentFailure? {
        let lower = text.lowercased()
        if ["authentication_failed", "not logged in", "not signed in", "invalid api key", "/login", "authentication_error"].contains(where: lower.contains) { return .notSignedIn }
        if ["rate_limit", "rate limit", "usage limit", "hit your limit", "limit reached", "limit_reached", "429"].contains(where: lower.contains) { return .limitReached }
        return nil
    }

    private func activity(_ name: String, _ input: Object) -> AgentActivity? {
        let file = input["file_path"] as? String ?? ""
        let path = file.hasPrefix(folder) ? String(file.dropFirst(folder.count)) : file
        switch name {
        case "Read": return .reading(path)
        case "Edit", "Write": return .editing(path)
        case "Glob", "Grep": return .searching(input["pattern"] as? String ?? "")
        case "Bash": return .running(input["command"] as? String ?? "")
        case "WebSearch": return .searchingWeb(input["query"] as? String ?? "")
        case "WebFetch": return .searchingWeb(input["url"] as? String ?? "")
        default: return nil
        }
    }

    private func permission(_ name: String, _ input: Object, _ original: JSON) -> PermissionRequest.Kind {
        if name == "Bash", let command = input["command"] as? String { return .command(command) }
        if name == "Read", let path = input["file_path"] as? String { return .read(path: path) }
        if ["Edit", "Write"].contains(name), let path = input["file_path"] as? String { return .edit(path: path) }
        if ["Grep", "Glob"].contains(name), let path = input["path"] as? String { return .read(path: path) }
        if name == "WebFetch", let url = input["url"] as? String { return .network(url) }
        if name == "WebSearch", let query = input["query"] as? String { return .network(query) }
        return .other(tool: name, input: original.text)
    }
}

private extension JSON {
    init?(claude value: Any) {
        switch value {
        case let text as String: self = .string(text)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() { self = .bool(number.boolValue) }
            else if Int(exactly: number.doubleValue) != nil || number.doubleValue.rounded() != number.doubleValue { self = .number(number.doubleValue) }
            else { return nil }
        case is NSNull: self = .null
        case let array as [Any]:
            let items = array.compactMap(JSON.init(claude:))
            guard items.count == array.count else { return nil }
            self = .array(items)
        case let object as [String: Any]:
            let fields = object.compactMapValues(JSON.init(claude:))
            guard fields.count == object.count else { return nil }
            self = .object(Array(fields))
        default: return nil
        }
    }
}
