import Foundation
import Observation

@MainActor @Observable public final class TaskCenter {
    public enum StartError: Error, Equatable { case chooseProject([Project]) }
    public enum Change: Equatable, Sendable {
        case needsPermission(UUID, PermissionRequest, PermissionPolicy.Verdict)
        /// The question on screen no longer needs an answer.
        case withdrawn(UUID)
        case finished(UUID), background(UUID), silent(UUID)
    }

    public private(set) var tasks: [AgentTask] = []
    public var latest: AgentTask? { tasks.first }
    public var onChange: ((Change) -> Void)?
    public static let history = URL.applicationSupportDirectory.appending(path: "Vox/tasks.json")

    private let open: @Sendable (CodingAgent, AgentJob) async throws -> any AgentSession
    private let file: URL?
    /// Off when the user keeps no history. Tasks are then gone when Vox quits.
    @ObservationIgnored public var isSaved = true { didSet { if isSaved != oldValue { isSaved ? save() : removeFile() } } }
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    /// Started while history was off, so never written down.
    @ObservationIgnored private var unsaved: Set<UUID> = []
    @ObservationIgnored private var runs: [UUID: Run] = [:]
    @ObservationIgnored private var questions: [(id: UUID, request: PermissionRequest, verdict: PermissionPolicy.Verdict)] = []

    @MainActor private final class Run {
        let model: String?, note: String
        var session: (any AgentSession)?
        var worker: Task<Void, Never>?
        var silence: Task<Void, Never>?
        var background: Task<Void, Never>?
        var closing: Task<Void, Never>?
        var allowed = Set<Data>()
        var follows: UUID?
        var hasStarted = false
        init(model: String?, note: String) { self.model = model; self.note = note }
        deinit {
            worker?.cancel()
            silence?.cancel()
            background?.cancel()
            if closing == nil, let session { Task { await session.stop() } }
        }
    }

    public init(open: @escaping @Sendable (CodingAgent, AgentJob) async throws -> any AgentSession,
                file: URL? = TaskCenter.history, now: @escaping @Sendable () -> Date = Date.init,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.open = open
        self.file = file
        self.now = now
        self.sleep = sleep
        guard let file, let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([AgentTask].self, from: data) else { return }
        tasks = saved
        for i in tasks.indices where tasks[i].isActive {
            tasks[i].state = .finished(.failed(.quit))
            tasks[i].ended = now()
            tasks[i].activity = nil
        }
        save()
    }

    public func status(agent: CodingAgent? = nil) -> AgentTask? {
        let matching = tasks.filter { agent == nil || $0.agent == agent }
        return matching.first(where: \.isActive) ?? matching.first
    }

    /// `note` goes to the agent after the request, and is not shown.
    @discardableResult public func start(_ request: WorkRequest, defaultAgent: CodingAgent, projects: [Project],
                                         models: [CodingAgent: String] = [:], note: String = "") throws -> UUID {
        let date = now()
        let previous = latest.flatMap { task -> AgentTask? in
            guard request.size != .lookUp, let project = task.project, !request.isOnMac || project.isMac else { return nil }
            if request.continues { return task }
            guard !project.isMac, request.agent == nil, request.project == nil, let ended = task.ended,
                  (0...600).contains(date.timeIntervalSince(ended)) else { return nil }
            return task
        }
        let agent = request.agent ?? previous?.agent ?? defaultAgent
        var project: Project?
        if request.size != .lookUp {
            if request.isOnMac {
                project = .mac
            } else if let spoken = request.project {
                let matches = ProjectIndex.matches(spoken, in: projects)
                guard matches.count <= 1 else { throw StartError.chooseProject(matches) }
                // The agent looks for one that Vox did not find.
                project = matches.first ?? .mac
            } else if let last = previous?.project ?? tasks.lazy.compactMap(\.project).first(where: { !$0.isMac }), last.isMac || projects.contains(last) {
                project = last
            } else if projects.count == 1, previous == nil {
                project = projects[0]
            } else if projects.isEmpty {
                project = .mac
            } else { throw StartError.chooseProject(projects) }
        }

        var task = AgentTask(agent: agent, project: project, size: request.size, request: request.task, started: date)
        let run = Run(model: request.size == .small ? models[agent] : nil, note: note)
        if let previous, previous.agent == agent, previous.project == project, previous.isActive {
            run.follows = previous.id
            task.sessionID = previous.sessionID
        } else if let previous, previous.agent == agent, previous.project == project {
            tasks.removeFirst()
            task = AgentTask(id: previous.id, agent: agent, project: project, size: request.size, request: request.task,
                             sessionID: previous.sessionID, changedFiles: previous.changedFiles, answered: previous.answered, started: date)
        }
        tasks.insert(task, at: 0)
        runs[task.id] = run
        if !isSaved { unsaved.insert(task.id) }
        schedule()
        save()
        return task.id
    }

    private func schedule() {
        var busy = Set<String>(), big = 0
        for task in tasks where task.isActive && task.state != .queued {
            if let project = task.project { busy.insert(project.folder.resolvingSymlinksInPath().path) }
            if task.size == .big { big += 1 }
        }
        for i in tasks.indices.reversed() where tasks[i].state == .queued {
            let task = tasks[i]
            guard let run = runs[task.id], run.closing == nil else { continue }
            // Reserve even a queued project's place so a later small job cannot jump the queue.
            if let project = task.project, !busy.insert(project.folder.resolvingSymlinksInPath().path).inserted { continue }
            if task.size == .big {
                guard big < 3 else { continue }
                big += 1
            }
            tasks[i].state = .starting
            launch(task, run)
        }
    }

    private func launch(_ task: AgentTask, _ run: Run) {
        let id = task.id
        let job = AgentJob(size: task.size, project: task.project, model: run.model, sessionID: task.sessionID)
        let prompt = task.request + (run.note.isEmpty ? "" : "\n\n" + run.note)
        if task.size != .big { run.background = timer(.seconds(20), .background(id)) }
        run.silence = timer(.seconds(120), .silent(id))
        run.worker = Task { [weak self, weak run, open] in
            do {
                try Task.checkCancellation()
                let session = try await open(task.agent, job)
                guard !Task.isCancelled, run != nil else { await session.stop(); return }
                run?.session = session
                try await session.send(prompt)
                for await event in session.events {
                    guard !Task.isCancelled else { return }
                    if case .finished(let outcome, let tokens) = event {
                        _ = self?.close(id, outcome, tokens)
                        return
                    }
                    try await self?.receive(event, id)
                }
                if !Task.isCancelled { _ = self?.close(id, .failed(.quit)) }
            } catch {
                if !Task.isCancelled { _ = self?.close(id, .failed(error as? AgentFailure ?? .other(String(describing: error)))) }
            }
        }
    }

    private func timer(_ duration: Duration, _ change: Change) -> Task<Void, Never> {
        Task { [weak self, sleep] in
            do { try await sleep(duration) } catch { return }
            if !Task.isCancelled { self?.onChange?(change) }
        }
    }

    private func receive(_ event: AgentEvent, _ id: UUID) async throws {
        guard let i = tasks.firstIndex(where: { $0.id == id }), let run = runs[id], run.closing == nil else { return }
        run.silence?.cancel()
        if tasks[i].state == .starting { tasks[i].state = .working }
        if tasks[i].state == .working { run.silence = timer(.seconds(120), .silent(id)) }
        switch event {
        case .started(let sessionID):
            tasks[i].sessionID = sessionID
            run.hasStarted = true
            save()
        case .activity(let activity):
            tasks[i].activity = activity
            if case .editing(let path) = activity, !tasks[i].changedFiles.contains(path) { tasks[i].changedFiles.append(path) }
        case .message(let text): tasks[i].result = text
        case .needsPermission(let request):
            let verdict = tasks[i].project.map { PermissionPolicy.verdict(for: request, in: $0) } ?? .askWithClick
            if verdict == .allow || remembered(request, run, verdict) {
                try await run.session?.answer(request, .allow)
                return
            }
            run.silence?.cancel()
            if !questions.contains(where: { $0.id == id }) { tasks[i].state = .waiting(request) }
            questions.append((id, request, verdict))
            if questions.count == 1 { present() }
        case .withdrawn(let requestID):
            guard let index = questions.firstIndex(where: { $0.id == id && $0.request.id == requestID }) else { return }
            questions.remove(at: index)
            if let next = questions.first(where: { $0.id == id }) { tasks[i].state = .waiting(next.request) } else { tasks[i].state = .working }
            if index == 0 {
                onChange?(.withdrawn(id))
                present()
            }
        case .finished: break
        }
    }

    private func remembered(_ request: PermissionRequest, _ run: Run, _ verdict: PermissionPolicy.Verdict) -> Bool {
        guard verdict == .ask, case .command(let command) = request.kind else { return false }
        return run.allowed.contains(Data(command.utf8))
    }

    private func present() {
        if let first = questions.first { onChange?(.needsPermission(first.id, first.request, first.verdict)) }
    }

    /// Speech answers only the question on screen. A click can answer any that waits.
    @discardableResult public func answer(_ id: UUID, _ requestID: String, _ decision: PermissionDecision,
                                          forTask: Bool = false, clicked: Bool = false) async -> Bool {
        guard let index = questions.firstIndex(where: { $0.id == id && $0.request.id == requestID }), index == 0 || clicked,
              case let first = questions[index],
              decision != .allow || clicked || first.verdict != .askWithClick,
              let i = tasks.firstIndex(where: { $0.id == id }), let run = runs[id], run.closing == nil,
              let session = run.session else { return false }
        questions.remove(at: index)
        tasks[i].answered.append(.init(request: first.request, allowed: decision == .allow))
        if forTask, decision == .allow, first.verdict == .ask, case .command(let command) = first.request.kind {
            run.allowed.insert(Data(command.utf8))
        }
        let repeats = questions.filter { $0.id == id && remembered($0.request, run, $0.verdict) }
        questions.removeAll { $0.id == id && remembered($0.request, run, $0.verdict) }
        if let next = questions.first(where: { $0.id == id }) {
            tasks[i].state = .waiting(next.request)
        } else {
            tasks[i].state = .working
            run.silence = timer(.seconds(120), .silent(id))
        }
        if index == 0 { present() }
        do {
            try await session.answer(first.request, decision)
            for repeatQuestion in repeats where run.closing == nil { try await session.answer(repeatQuestion.request, .allow) }
        } catch {
            if runs[id] === run { await close(id, .failed(error as? AgentFailure ?? .quit))?.value }
            return false
        }
        return true
    }

    public func stop(_ id: UUID) async { await close(id, .stopped)?.value }

    public func stopAll() async {
        let closing = tasks.compactMap { close($0.id, .stopped) }
        for task in closing { await task.value }
    }

    private func close(_ id: UUID, _ outcome: AgentOutcome, _ tokens: TokenUse? = nil) -> Task<Void, Never>? {
        guard let run = runs[id] else { return nil }
        if let closing = run.closing { return closing }
        run.worker?.cancel()
        run.silence?.cancel()
        run.background?.cancel()
        let current = questions.first?.id == id
        questions.removeAll { $0.id == id }
        let closing = Task { [weak self, session = run.session, worker = run.worker] in
            if let session { await session.stop() } else { await worker?.value }
            guard let self, let i = tasks.firstIndex(where: { $0.id == id }) else { return }
            for j in tasks.indices where runs[tasks[j].id]?.follows == id {
                tasks[j].sessionID = tasks[i].sessionID
            }
            // The agent no longer has that session, so the next try starts a new one.
            if !run.hasStarted, case .failed = outcome { tasks[i].sessionID = nil }
            runs[id] = nil
            tasks[i].state = .finished(outcome)
            tasks[i].ended = now()
            tasks[i].tokens = tokens
            tasks[i].activity = nil
            schedule()
            save()
            onChange?(.finished(id))
        }
        run.closing = closing
        if current { present() }
        return closing
    }

    public func clear() {
        tasks.removeAll { !$0.isActive }
        removeFile()
        // Running tasks can still be continued if Vox quits.
        if !tasks.isEmpty { save() }
    }

    private func removeFile() { if let file { try? FileManager.default.removeItem(at: file) } }

    public func setSummary(_ summary: String, for id: UUID) {
        guard let i = tasks.firstIndex(where: { $0.id == id && !$0.isActive }) else { return }
        tasks[i].summary = summary
        save()
    }

    private func save() {
        guard let file, isSaved else { return }
        let folder = file.deletingLastPathComponent()
        let temp = folder.appending(path: UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var finished = 0
            let saved = tasks.filter { task in
                if unsaved.contains(task.id) { return false }
                if task.isActive { return true }
                finished += 1
                return finished <= 100
            }
            let data = try JSONEncoder().encode(saved)
            guard FileManager.default.createFile(atPath: temp.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { return }
            defer { try? FileManager.default.removeItem(at: temp) }
            try data.write(to: temp)
            _ = rename(temp.path, file.path)
        } catch { return }
    }
}
