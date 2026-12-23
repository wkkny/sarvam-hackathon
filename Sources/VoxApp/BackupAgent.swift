import SwiftUI
import VoxCore

/// The coding agent that helps with hard commands, if the user picked one.
@Observable
final class BackupAgent {
    static let shared = BackupAgent()
    private static let agentKey = "backupAgent"
    private static func modelKey(_ agent: CodingAgent) -> String { "backupModel." + agent.rawValue }

    enum Status: Equatable { case idle, checking, failed }

    private(set) var agent = UserDefaults.standard.string(forKey: agentKey).flatMap(CodingAgent.init)
    private(set) var model: String?
    private(set) var installed: [CodingAgent] = []
    private(set) var models: [String] = []
    private(set) var status = Status.idle
    @ObservationIgnored private var current: BackupModel?
    @ObservationIgnored private var check: Task<Void, Never>?

    private init() { model = agent.flatMap { UserDefaults.standard.string(forKey: Self.modelKey($0)) } }

    /// Nil when the user picked none, or it is no longer installed.
    func helper() async -> BackupModel? {
        guard let agent else { return nil }
        if let current, current.agent == agent, current.model == model { return current }
        let old = current, model = model
        let new = await BackupModel(agent, model: model)
        guard agent == self.agent, model == self.model else { return new }
        current = new
        await old?.stop()
        return new
    }

    /// For the Settings page.
    func load() async {
        var found: [CodingAgent] = []
        for agent in CodingAgent.allCases where await agent.find() != nil { found.append(agent) }
        installed = found
        if let agent, models.isEmpty { models = (try? await BackupModel(agent, model: nil)?.models()) ?? [] }
    }

    func choose(_ agent: CodingAgent?) {
        guard agent != self.agent else { return }
        self.agent = agent
        UserDefaults.standard.set(agent?.rawValue, forKey: Self.agentKey)
        model = agent.flatMap { UserDefaults.standard.string(forKey: Self.modelKey($0)) }
        models = []
        verify()
    }

    func choose(model: String) {
        guard let agent, model != self.model else { return }
        save(model, for: agent)
        verify()
    }

    private func save(_ model: String, for agent: CodingAgent) {
        self.model = model
        UserDefaults.standard.set(model, forKey: Self.modelKey(agent))
    }

    /// Asks one small question, so a missing sign-in shows up here and not during a command.
    private func verify() {
        check?.cancel()
        status = agent == nil ? .idle : .checking
        check = Task {
            guard let agent else {
                await current?.stop()
                current = nil
                return
            }
            if models.isEmpty {
                let found = (try? await BackupModel(agent, model: nil)?.models()) ?? []
                guard !Task.isCancelled else { return }
                models = found
                if model.map(found.contains) != true, let fastest = agent.fastest(of: found) { save(fastest, for: agent) }
            }
            let works = (try? await helper()?.ask(#"Reply {"ok":true}"#, timeout: .seconds(20)))?.contains("ok") == true
            guard !Task.isCancelled else { return }
            status = works ? .idle : .failed
        }
    }
}

struct BackupAgentRows: View {
    private var backup: BackupAgent { .shared }

    /// The picked one stays in the list even if it was uninstalled.
    private var options: [(CodingAgent?, String)] {
        [(nil, L("Off"))] + CodingAgent.allCases.filter { backup.installed.contains($0) || backup.agent == $0 }.map { ($0, $0.title) }
    }

    var body: some View {
        ControlRow(name: L("Backup model"), detail: L("Helps with hard commands. Sees your file names.")) {
            Dropdown(name: L("Backup model"), options: options, selection: Binding(get: { backup.agent }, set: { backup.choose($0) }))
        } below: {
            switch backup.status {
            case .idle: EmptyView()
            case .checking: Text(L("Checking…")).role(.small).foregroundStyle(Color.quiet)
            case .failed: Text(L("%@ didn't answer. Check that you're signed in to it.", backup.agent?.title ?? "")).role(.small).foregroundStyle(Color.danger)
            }
        }
        .task { await backup.load() }
        if backup.agent != nil, !backup.models.isEmpty {
            ControlRow(name: L("Model")) {
                Dropdown(name: L("Model"), options: backup.models.map { ($0, $0) }, selection: Binding(get: { backup.model ?? "" }, set: { backup.choose(model: $0) }))
            }
        }
    }
}
