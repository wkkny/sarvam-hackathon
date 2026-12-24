import AppKit
import VoxCore

/// Connects the agents' tasks to the pill, the window and the voice.
final class AgentDesk {
    let center: TaskCenter
    private let pill: PillPanel
    private let model: AppModel
    /// The small task or look up the user is waiting for, shown until it ends or takes too long.
    private var awaited: AgentTask.ID?
    /// Finished while something else was on screen.
    private var unseen: [AgentTask.ID] = []
    private var question: (task: AgentTask.ID, request: PermissionRequest, needsClick: Bool)?
    private var spokenQuestion: String?
    private var shownAt: ContinuousClock.Instant?

    var client: () -> SarvamClient? = { nil }
    /// Whether the user is speaking or a command is running.
    var isBusy: () -> Bool = { false }
    var speak: (_ text: String, _ language: String) -> Void = { _, _ in }
    var stopSpeaking: () -> Void = {}
    var openProjects: () -> Void = {}
    var openTask: (AgentTask.ID) -> Void = { _ in }

    init(pill: PillPanel, model: AppModel, file: URL? = TaskCenter.history) {
        center = TaskCenter(open: AgentLauncher.open, file: file)
        self.pill = pill
        self.model = model
        center.onChange = { [weak self] in self?.changed($0) }
        pill.model.onStopTask = { [weak self] id in Task { await self?.center.stop(id) } }
        pill.model.onAnswerPermission = { [weak self] id, request, allowed in
            self?.answer(id, request, allowed ? .allow : .deny(message: "The user said no."), clicked: true)
        }
        pill.model.onOpenTask = { [weak self] id in
            self?.stopSpeaking()
            self?.pill.hide()
            self?.openTask(id)
        }
        model.onContinueTask = { [weak self] id, words in self?.carryOn(id, words) }
        model.onClearTasks = { [weak self] in self?.center.clear() }
        follow()
    }

    /// Keeps the pill and the Tasks page up to date.
    private func follow() {
        withObservationTracking {
            model.tasks = center.tasks
            center.isSaved = model.library.keepsHistory
        } onChange: { [weak self] in Task { @MainActor in self?.follow() } }
    }

    // MARK: Starting

    /// `quietly` leaves the pill to the rest of the command. The result still comes when it is done.
    /// `said` is what the user said, when `request` puts it another way.
    func start(_ request: WorkRequest, said: String? = nil, projects: [Project]? = nil, quietly: Bool = false) {
        let settings = AgentSettings.shared
        if let agent = request.agent, !AgentSettings.doTasks.contains(agent) { return pill.show(.failure(L("%@ can't take tasks yet", agent.title))) }
        // An agent that can only work out commands leaves the work to Claude Code.
        let agent = settings.agent.flatMap { AgentSettings.doTasks.contains($0) ? $0 : nil } ?? .claude
        do {
            let id = try center.start(request, defaultAgent: agent, projects: projects ?? model.projects.projects,
                                      models: settings.agent == agent ? settings.model.map { [agent: $0] } ?? [:] : [:], note: AnswerLanguage.saved.replyNote(for: said ?? request.task) + (said.map { " They said: \($0)" } ?? ""))
            model.tasks = center.tasks
            guard !quietly else { return }
            // Behind another task in the same project, it could wait for minutes.
            guard request.size != .big, center.tasks.first(where: { $0.id == id })?.state != .queued else { return pill.show(.tasks) }
            awaited = id
            pill.show(.live(said ?? request.task))
            pill.model.isWorking = true
        } catch TaskCenter.StartError.chooseProject(let projects) {
            pill.show(.choices(L("Which project?"), projects.prefix(8).map { project in
                Choice(title: project.name, detail: (project.folder.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath) { [weak self] in
                    var request = request
                    request.project = project.name
                    self?.start(request, projects: [project])
                }
            }))
        } catch {
            pill.show(.failure(L("Add a project folder first")))
            openProjects()
        }
    }

    private func carryOn(_ id: AgentTask.ID, _ words: String) {
        guard let task = center.tasks.first(where: { $0.id == id }), let project = task.project else { return }
        start(.init(task: words, size: .big, agent: task.agent, project: project.name, continues: center.latest?.id == id), projects: [project])
    }

    func control(_ command: TaskCommand, _ agent: CodingAgent?) {
        guard let task = center.status(agent: agent) else { return pill.show(.hint(L("No task is running"))) }
        switch command {
        case .status:
            guard task.isActive else { return present(task) }
            pill.show(.tasks)
            say("\(task.agent.title): \(task.status)")
        case .stop:
            guard task.isActive else { return pill.show(.hint(L("No task is running"))) }
            Task { await center.stop(task.id) }
            pill.show(.hint(L("Stopped")))
        }
    }

    /// Esc, or a new command. True if a task the user was waiting for was stopped.
    func dismissAwaited(stops: Bool) {
        if stops, let awaited { Task { await center.stop(awaited) } }
        awaited = nil
    }

    // MARK: Questions

    /// The question on screen, if speech may answer it and the user has had time to see it.
    var questionToAnswer: (task: AgentTask, request: PermissionRequest)? {
        guard case .permission(let task, let request, needsClick: false) = pill.model.state, let shownAt, ContinuousClock.now - shownAt > .milliseconds(500) else { return nil }
        return (task, request)
    }

    /// Only a clear yes is a yes. Anything else goes to the agent as a no, with the user's words.
    func reply(_ words: String, to asked: (task: AgentTask, request: PermissionRequest)) {
        // Another question may have taken its place while the user spoke.
        guard let question, question.task == asked.task.id, question.request == asked.request else { return pill.hide() }
        switch SpokenReply.read(words) {
        case .yes: answer(question.task, question.request, .allow)
        case .no: answer(question.task, question.request, .deny(message: "The user said no."))
        case .unclear: answer(question.task, question.request, .deny(message: "The user did not say yes. They said: \(words)"))
        }
    }

    private func answer(_ id: AgentTask.ID, _ request: PermissionRequest, _ decision: PermissionDecision, clicked: Bool = false) {
        if let current = question, current.task == id, current.request == request {
            guard clicked || !current.needsClick || decision != .allow else { return }
            question = nil
            stopSpeaking()
        } else if !clicked { return }
        // Clicked on the Tasks page, while the pill asks about another task.
        let isOnScreen = question == nil
        Task {
            let wasSent = await center.answer(id, request.id, decision, clicked: clicked)
            // The user may already be saying something else.
            guard isOnScreen, !isBusy() else { return }
            pill.show(wasSent ? .tasks : .failure(L("Something went wrong")))
            // The next question may have come in the meantime.
            showNext()
        }
    }

    // MARK: Showing

    private func changed(_ change: TaskCenter.Change) {
        model.tasks = center.tasks
        switch change {
        case .needsPermission(let id, let request, let verdict):
            question = (id, request, verdict == .askWithClick)
            if awaited == id { awaited = nil; pill.show(.tasks) }
            showNext()
        case .withdrawn(let id):
            guard question?.task == id else { return }
            question = nil
            if case .permission = pill.model.state { pill.show(.tasks) }
        case .finished(let id): finished(id)
        case .background(let id):
            guard awaited == id else { return }
            awaited = nil
            pill.show(.tasks)
            if let task = center.tasks.first(where: { $0.id == id }) { say(L("%@ is still working. I'll tell you when it's done.", task.agent.title)) }
        case .silent(let id):
            guard let task = center.tasks.first(where: { $0.id == id }), !isBusy(), pill.model.state.canBeReplaced else { return }
            pill.show(.hint(L("%@ has sent nothing for two minutes", task.agent.title)))
        }
    }

    private func finished(_ id: AgentTask.ID) {
        if let current = question, !center.tasks.contains(where: { $0.id == current.task && $0.isActive }) { question = nil }
        if question == nil, showsOldQuestion { pill.hide() }
        guard let task = center.tasks.first(where: { $0.id == id }) else { return }
        switch task.state {
        case .finished(.done): AgentSettings.shared.report(nil, for: task.agent)
        case .finished(.failed(let failure)) where [.notSignedIn, .limitReached, .notInstalled].contains(failure): AgentSettings.shared.report(failure, for: task.agent)
        case .finished(.stopped):
            // The user stopped it, so there is nothing to tell.
            if awaited == id {
                awaited = nil
                pill.hide()
            }
            return
        default: break
        }
        Task {
            // Small tasks already end in a sentence or two.
            if task.size == .big, task.failure == nil, let result = task.result,
               let summary = try? await client()?.summary(of: result, for: task.request, answersIn: .saved) { center.setSummary(summary, for: id) }
            guard let task = center.tasks.first(where: { $0.id == id }), !task.isActive else { return }
            model.library.record(.init(command: task.request, kind: .agent, outcome: Self.spoken(task), sender: task.agent.title, details: task.result))
            if awaited == id {
                awaited = nil
                present(task)
            } else {
                unseen.append(id)
                showNext()
            }
        }
    }

    /// Shows a question first, then results. False if there is nothing to show, or something else is on screen.
    @discardableResult func showNext() -> Bool {
        guard !isBusy(), pill.model.state.canBeReplaced || showsOldQuestion else { return false }
        if let question, let task = center.tasks.first(where: { $0.id == question.task }) {
            pill.model.shortcut = model.setup.shortcut.description
            pill.show(.permission(task, question.request, needsClick: question.needsClick))
            shownAt = .now
            let key = "\(question.task) \(question.request.id)"
            if spokenQuestion != key {
                spokenQuestion = key
                say(question.needsClick ? L("%@ needs a click to go on", task.agent.title) : L("%@ is asking to go ahead. Yes or no?", task.agent.title))
            }
            return true
        }
        guard let id = unseen.first else { return false }
        unseen.removeFirst()
        guard let task = center.tasks.first(where: { $0.id == id && !$0.isActive }) else { return showNext() }
        present(task)
        return true
    }

    /// The question on screen was settled another way, such as by its task ending.
    private var showsOldQuestion: Bool {
        guard case .permission(let task, let request, _) = pill.model.state else { return false }
        return question?.task != task.id || question?.request != request
    }

    private func present(_ task: AgentTask) {
        if task.size == .lookUp, task.failure == nil, let result = task.result {
            pill.show(.answer(result, to: task.request))
        } else {
            pill.show(.taskResult(task))
        }
        let text = Self.spoken(task)
        if task.failure == nil, text != L("%@ is done", task.agent.title) { speak(text, AnswerLanguage.saved.voiceTag(for: text)) } else { say(text) }
    }

    /// Never the whole of a long result, which the user can read.
    private static func spoken(_ task: AgentTask) -> String {
        if let failure = task.failure { return failure.text(task.agent) }
        if let summary = task.summary { return summary }
        if task.size != .big, let result = task.result, result.count < 400 { return result.filter { !"`*#".contains($0) } }
        return L("%@ is done", task.agent.title)
    }

    /// For the interface's own words.
    private func say(_ text: String) { speak(text, Localizer.shared.language.voiceTag(for: text)) }
}
