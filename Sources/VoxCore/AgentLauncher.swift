import Foundation

public enum AgentLauncher {
    public static func open(_ agent: CodingAgent, _ job: AgentJob) async throws -> any AgentSession {
        if let project = job.project, project.isMac { try FileManager.default.createDirectory(at: project.folder, withIntermediateDirectories: true) }
        return switch agent {
        case .claude: try await ClaudeSession.open(job)
        case .codex: try await CodexSession.open(job)
        case .openCode: try await OpenCodeSession.open(job)
        }
    }
}
