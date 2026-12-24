import Foundation

public enum AgentLauncher {
    public static func open(_ agent: CodingAgent, _ job: AgentJob) async throws -> any AgentSession {
        switch agent {
        case .claude: return try await ClaudeSession.open(job)
        case .codex, .openCode: throw AgentFailure.other("Not available yet")
        }
    }
}
