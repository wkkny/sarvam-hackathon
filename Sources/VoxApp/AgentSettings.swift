import SwiftUI
import VoxCore

/// Which coding agent works out commands, and with which model. The first installed one, until the user picks another or none.
@Observable
final class AgentSettings {
    static let shared = AgentSettings()
    private static let agentKey = "backupAgent", off = "off", readyKey = "readyAgents"
    private static func modelKey(_ agent: CodingAgent) -> String { "backupModel." + agent.rawValue }

    enum Status: Equatable {
        case notInstalled
        /// Installed, but nobody has asked it anything yet.
        case unchecked
        case checking, ready
        case failed(AgentFailure)
    }

    /// The agents that can take on tasks. The others only work out commands.
    static let doTasks: Set<CodingAgent> = [.claude]

    /// An agent, "off", or nil if the user never chose.
    private var choice = UserDefaults.standard.string(forKey: agentKey)
    private var savedModels: [CodingAgent: String] = [:]
    private(set) var installed: [CodingAgent] = []
    private(set) var outdated: Set<CodingAgent> = []
    private(set) var models: [String] = []
    private var checked: [CodingAgent: Status] = [:]
    @ObservationIgnored private var hasLooked = false
    @ObservationIgnored private var current: Decider?
    @ObservationIgnored private var checking: Task<Void, Never>?
    @ObservationIgnored private var listing: Task<Void, Never>?

    /// Asks the agent something tiny. Nil means it answered. Only called when the user picks an agent or presses Check.
    @ObservationIgnored var check: (CodingAgent, _ model: String?) async -> AgentFailure? = { await AgentSettings.shared.ask($0, $1) }

    private init() {
        for agent in CodingAgent.allCases { savedModels[agent] = UserDefaults.standard.string(forKey: Self.modelKey(agent)) }
        for agent in (UserDefaults.standard.stringArray(forKey: Self.readyKey) ?? []).compactMap(CodingAgent.init) { checked[agent] = .ready }
    }

    /// Nil when agents are off, or none is installed.
    var agent: CodingAgent? { choice == Self.off ? nil : choice.flatMap(CodingAgent.init) ?? installed.first }

    /// For commands and small tasks.
    var model: String? { agent.flatMap { savedModels[$0] } }

    func status(of agent: CodingAgent) -> Status { installed.contains(agent) ? checked[agent] ?? .unchecked : .notInstalled }

    /// The same agent, for choosing between files.
    func helper() async -> BackupModel? { await decider()?.model }

    /// Works out commands. Nil when agents are off, or none is installed.
    func decider() async -> Decider? {
        if !hasLooked { await look() }
        guard let agent else { return nil }
        // Without a model, Codex and OpenCode would use the user's own, which can be a slow one.
        if model == nil, listing == nil { listing = Task { await listModels() } }
        let model = model
        if let current, current.model.agent == agent, current.model.model == model { return current }
        let old = current
        let new = await Decider(agent, model: model)
        guard agent == self.agent, model == self.model else { return new }
        current = new
        await old?.stop()
        return new
    }

    /// For the Settings page. Asks the agents nothing.
    func load() async {
        guard !isMadeUp else { return }
        await look()
        if models.isEmpty { await listModels() }
        var old: Set<CodingAgent> = []
        for agent in installed where await agent.isOutdated() { old.insert(agent) }
        outdated = old
    }

    func choose(_ agent: CodingAgent?) {
        guard agent != self.agent else { return }
        choice = agent?.rawValue ?? Self.off
        UserDefaults.standard.set(choice, forKey: Self.agentKey)
        models = []
        verify()
    }

    func choose(model: String) {
        guard let agent, model != self.model else { return }
        save(model, for: agent)
        verify()
    }

    /// What a check or a task found out: nil if the agent works.
    func report(_ failure: AgentFailure?, for agent: CodingAgent) {
        checked[agent] = failure.map(Status.failed) ?? .ready
        UserDefaults.standard.set(checked.filter { $0.value == .ready }.map(\.key.rawValue).sorted(), forKey: Self.readyKey)
    }

    func verify() {
        checking?.cancel()
        for (agent, status) in checked where status == .checking { checked[agent] = nil }
        guard let agent else {
            Task { [current] in await current?.stop() }
            return current = nil
        }
        checked[agent] = .checking
        checking = Task {
            if models.isEmpty { await listModels() }
            guard !Task.isCancelled else { return }
            let failure = await check(agent, model)
            if !Task.isCancelled { report(failure, for: agent) }
        }
    }

    private func ask(_ agent: CodingAgent, _ model: String?) async -> AgentFailure? {
        guard let helper = await helper() else { return .notInstalled }
        return (try? await helper.ask(#"Files: this only checks that you answer. Reply {"ok":true}"#, timeout: .seconds(20)))?.contains("ok") == true ? nil : .other("")
    }

    private func look() async {
        var found: [CodingAgent] = []
        for agent in CodingAgent.allCases where await agent.find() != nil { found.append(agent) }
        installed = found
        hasLooked = true
    }

    private func listModels() async {
        guard let agent else { return }
        let found = (try? await BackupModel(agent, model: nil)?.models()) ?? []
        guard agent == self.agent, !found.isEmpty else { return }
        models = found
        if savedModels[agent].map(found.contains) != true, let fastest = agent.fastest(of: found) { save(fastest, for: agent) }
    }

    private func save(_ model: String, for agent: CodingAgent) {
        savedModels[agent] = model
        UserDefaults.standard.set(model, forKey: Self.modelKey(agent))
    }

    @ObservationIgnored private var isMadeUp = false
    #if DEBUG
    /// For snapshots, so they do not depend on what this Mac has.
    func makeUp(installed: [CodingAgent], _ checked: [CodingAgent: Status], models: [String]) {
        isMadeUp = true
        choice = nil
        self.installed = installed
        self.checked = checked
        self.models = models
        savedModels = installed.first.map { [$0: models[0]] } ?? [:]
    }
    #endif
}

struct AgentRows: View {
    private var settings: AgentSettings { .shared }

    private struct Line: Identifiable { let id: CodingAgent }

    /// The picked one stays in the list even if it was uninstalled.
    private var options: [(CodingAgent?, String)] {
        CodingAgent.allCases.filter { settings.installed.contains($0) || settings.agent == $0 }.map { ($0, $0.title) } + [(nil, L("Off"))]
    }

    /// The picked one is shown even before the list has loaded.
    private var models: [String] { settings.models.isEmpty ? [settings.model].compactMap(\.self) : settings.models }

    var body: some View {
        ControlRow(name: L("Agents"), detail: L("Commands and names of apps and files go to its company.")) {
            Dropdown(name: L("Default agent"), options: options, selection: Binding(get: { settings.agent }, set: { settings.choose($0) }))
        } below: {
            Rows(items: CodingAgent.allCases.map(Line.init)) { row($0.id) }
        }
        .task { await settings.load() }
        if settings.agent != nil {
            ControlRow(name: L("Model"), detail: L("For commands and small tasks.")) {
                Dropdown(name: L("Model"), options: models.map { ($0, $0) }, selection: Binding(get: { settings.model ?? "" }, set: { settings.choose(model: $0) }))
                    .disabled(models.isEmpty)
            }
        }
    }

    private func row(_ agent: CodingAgent) -> some View {
        let status = settings.status(of: agent)
        return HStack(spacing: 10) {
            AgentMark(agent: agent)
            Text(agent.title).role(.label).fixedSize()
            if status != .notInstalled, !AgentSettings.doTasks.contains(agent) { Text(L("Commands only")).role(.small).foregroundStyle(Color.quiet) }
            Spacer(minLength: 0)
            if agent == settings.agent, ![.notInstalled, .checking, .ready].contains(status) {
                Button(L("Check")) { settings.verify() }.buttonStyle(.quiet).accessibilityLabel("\(L("Check")), \(agent.title)")
            }
            if settings.outdated.contains(agent) { Text(L("Update %@", agent.title)).role(.small).foregroundStyle(Color.danger) } else {
                label(status, agent).role(.small).multilineTextAlignment(.trailing)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func label(_ status: AgentSettings.Status, _ agent: CodingAgent) -> some View {
        switch status {
        case .notInstalled: Text(L("Not installed")).foregroundStyle(Color.quiet)
        case .unchecked: Text(L("Installed")).foregroundStyle(Color.quiet)
        case .checking: Text(L("Checking…")).foregroundStyle(Color.quiet)
        case .ready: Text(L("Ready")).foregroundStyle(Color.good)
        case .failed(.notInstalled): Text(L("Not installed")).foregroundStyle(Color.quiet)
        case .failed(.notSignedIn): Text(L("Not signed in")).foregroundStyle(Color.danger)
        case .failed(.limitReached): Text(L("%@ has reached its limit", agent.title)).foregroundStyle(Color.danger)
        case .failed(.quit), .failed(.other): Text(L("%@ didn't answer. Check that you're signed in to it.", agent.title)).foregroundStyle(Color.danger)
        }
    }
}

/// The agent's app icon in the window, in the same slot as other icons.
struct AgentMark: View {
    let agent: CodingAgent

    var body: some View {
        if let icon = AgentIcon.image(for: agent.title) {
            // App icons have a clear border, so this lines up with the symbols.
            Image(nsImage: icon).resizable().frame(width: 20, height: 20).padding(.horizontal, -1).accessibilityHidden(true)
        } else {
            Icon(name: HistoryItem.Kind.agent.icon).foregroundStyle(Color.accent)
        }
    }
}
