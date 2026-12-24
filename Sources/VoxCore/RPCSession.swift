import Foundation

/// What one agent's messages mean. Codex and OpenCode both speak JSON-RPC, one message per line, but say different things in it.
protocol AgentDialect: Sendable {
    /// Why the agent could not go on, if it said so before it quit.
    var failure: AgentFailure? { get }
    mutating func prompt(_ text: String) -> RPCCall
    /// Everything the agent sends during a turn: notifications, its own requests, and the reply to the prompt.
    mutating func receive(_ message: [String: Any]) -> RPCStep
    /// Nil if there is no such question.
    mutating func answer(_ request: PermissionRequest, _ decision: PermissionDecision) -> RPCStep?
}

struct RPCCall: Sendable {
    let method: String, params: JSON
}

/// Parsed JSON, which nothing changes.
struct RPCReply: @unchecked Sendable { let fields: [String: Any] }

struct RPCStep: Sendable {
    var events: [AgentEvent] = []
    var replies: [JSON] = []
    /// Goes on with the same turn.
    var next: RPCCall?

    static func reply(_ id: JSON, _ result: JSON) -> JSON { ["jsonrpc": "2.0", "id": id, "result": result] }
    /// The agent waits for a reply to every request, so one Vox cannot show gets a no.
    static func refusal(_ id: JSON) -> JSON { ["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Vox can't show this request to the user"]] }
}

actor RPCSession<Dialect: AgentDialect>: AgentSession {
    typealias Reply = RPCReply

    nonisolated let events: AsyncStream<AgentEvent>
    private let feed: AsyncStream<AgentEvent>.Continuation
    private let process: LineProcess
    private var dialect: Dialect?
    private var calls: [Int: CheckedContinuation<Reply, any Error>] = [:]
    private var lastID = 0
    private var isWorking = false, closed = false

    /// `setUp` greets the agent and opens a session. It gets 30 seconds.
    static func open(_ agent: CodingAgent, _ arguments: [String], environment extra: [String: String] = [:], folder: URL,
                     setUp: @Sendable (isolated RPCSession) async throws -> (Dialect, sessionID: String)) async throws -> RPCSession {
        guard let command = await agent.find() else { throw AgentFailure.notInstalled }
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = await CodingAgent.folders.value.joined(separator: ":")
        environment.merge(extra) { $1 }
        let process: LineProcess
        do { process = try LineProcess(command, arguments, environment: environment, folder: folder) } catch { throw AgentFailure.other(error.localizedDescription) }
        let session = RPCSession(process)
        Task { [weak session, lines = process.lines] in
            for await line in lines { await session?.receive(line) }
            await session?.close(.failed(.quit))
        }
        let deadline = Task { try await Task.sleep(for: .seconds(30)); process.stop() }
        defer { deadline.cancel() }
        do {
            try await session.begin(setUp)
            return session
        } catch {
            await session.stop()
            throw error
        }
    }

    private init(_ process: LineProcess) {
        self.process = process
        (events, feed) = AsyncStream.makeStream()
    }

    private func begin(_ setUp: @Sendable (isolated RPCSession) async throws -> (Dialect, sessionID: String)) async throws {
        let (dialect, id) = try await setUp(self)
        self.dialect = dialect
        feed.yield(.started(sessionID: id))
    }

    func call(_ method: String, _ params: JSON) async throws -> Reply {
        guard !closed else { throw AgentFailure.quit }
        let id = try write(RPCCall(method: method, params: params))
        return try await withCheckedThrowingContinuation { calls[id] = $0 }
    }

    func notify(_ method: String) throws { try write(["jsonrpc": "2.0", "method": .string(method)]) }

    func send(_ prompt: String) throws {
        guard !closed, process.isRunning, let call = dialect?.prompt(prompt) else { throw AgentFailure.quit }
        guard !isWorking else { throw AgentFailure.other("The agent is already working") }
        isWorking = true
        try write(call)
    }

    func answer(_ request: PermissionRequest, _ decision: PermissionDecision) throws {
        guard isWorking, let step = dialect?.answer(request, decision) else { throw AgentFailure.other("No matching permission request") }
        try take(step)
    }

    func stop() { close(.stopped) }

    @discardableResult private func write(_ call: RPCCall) throws -> Int {
        lastID += 1
        try write(["jsonrpc": "2.0", "id": .number(Double(lastID)), "method": .string(call.method), "params": call.params])
        return lastID
    }

    private func write(_ message: JSON) throws {
        do { try process.send(message) } catch { close(.failed(.quit)); throw AgentFailure.quit }
    }

    private func take(_ step: RPCStep) throws {
        for reply in step.replies { try write(reply) }
        for event in step.events {
            if case .finished = event { isWorking = false }
            feed.yield(event)
        }
        if let next = step.next { try write(next) }
    }

    private func receive(_ line: Data) {
        // A broken character must not lose a whole message.
        guard let message = try? JSONSerialization.jsonObject(with: Data(String(decoding: line, as: UTF8.self).utf8)) as? [String: Any] else { return }
        if message["method"] == nil, let id = message["id"] as? Int, let call = calls.removeValue(forKey: id) {
            guard let error = message["error"] else { return call.resume(returning: Reply(fields: message["result"] as? [String: Any] ?? [:])) }
            return call.resume(throwing: AgentFailure(rpc: error))
        }
        guard isWorking, let step = dialect?.receive(message) else {
            if message["method"] != nil, let id = message["id"].flatMap(JSON.init(parsed:)) { try? write(RPCStep.refusal(id)) }
            return
        }
        try? take(step)
    }

    private func close(_ outcome: AgentOutcome) {
        guard !closed else { return }
        closed = true
        process.stop()
        for call in calls.values { call.resume(throwing: AgentFailure.quit) }
        calls = [:]
        if isWorking { feed.yield(.finished(outcome == .failed(.quit) ? dialect?.failure.map { .failed($0) } ?? outcome : outcome, nil)) }
        isWorking = false
        feed.finish()
    }

    deinit {
        process.stop()
        feed.finish()
    }
}

extension AgentFailure {
    init(rpc error: Any) {
        let fields = error as? [String: Any]
        // OpenCode puts what happened in `data`, under a general message.
        let details = (fields?["data"] as? [String: Any]).flatMap { $0["message"] as? String ?? $0["details"] as? String }
        let text = [details, fields?["message"] as? String].compactMap(\.self).first { !$0.isEmpty } ?? "The agent failed"
        self = AgentFailure(text: text) ?? ((fields?["code"] as? Int) == -32000 ? .notSignedIn : .other(text))
    }
}

/// The agent's open questions. One change to several files becomes a question for each, and needs a yes to all.
struct RPCQuestions {
    struct Group {
        let id: JSON
        /// What the agent calls the step this is about.
        let item: String
        var open: [PermissionRequest]
    }
    private var groups: [Group] = []

    mutating func ask(_ id: JSON, item: String, _ kinds: [PermissionRequest.Kind], reason: String?) -> [AgentEvent] {
        let requests = kinds.enumerated().map { PermissionRequest(id: kinds.count == 1 ? id.text : "\(id.text).\($0.offset)", kind: $0.element, reason: reason) }
        groups.append(Group(id: id, item: item, open: requests))
        return requests.map(AgentEvent.needsPermission)
    }

    /// The group is settled if `allowed` is not nil. `withdrawn` no longer need an answer.
    mutating func answer(_ request: PermissionRequest, _ decision: PermissionDecision) -> (group: Group, allowed: Bool?, withdrawn: [AgentEvent])? {
        guard let i = groups.firstIndex(where: { $0.open.contains(request) }) else { return nil }
        groups[i].open.removeAll { $0 == request }
        let group = groups[i]
        guard decision == .allow else {
            groups.remove(at: i)
            return (group, false, group.open.map { .withdrawn($0.id) })
        }
        guard group.open.isEmpty else { return (group, nil, []) }
        groups.remove(at: i)
        return (group, true, [])
    }

    mutating func withdraw(_ id: JSON) -> [AgentEvent] {
        guard let i = groups.firstIndex(where: { $0.id.text == id.text }) else { return [] }
        return groups.remove(at: i).open.map { .withdrawn($0.id) }
    }
}

extension PermissionRequest.Kind {
    /// A command that runs in another folder says so, as its paths mean something else there.
    static func command(_ command: String, in directory: String?, project: String) -> Self {
        guard let directory, !directory.isEmpty, directory != project, URL(filePath: directory).resolvingSymlinksInPath() != URL(filePath: project).resolvingSymlinksInPath() else { return .command(command) }
        return .command("cd '\(directory.replacing("'", with: "'\\''"))' && \(command)")
    }
}
