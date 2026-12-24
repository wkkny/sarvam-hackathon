import Foundation
import VoxCore

/// Asks about a picture of a window, as when the user asks about the screen.
func measureLook(_ arguments: [String]) async {
    // Sarvam takes no pictures, so it gets a text file.
    if arguments.count >= 3, arguments[0] == "sarvam", let key = ProcessInfo.processInfo.environment["SARVAM_API_KEY"], let text = try? String(contentsOfFile: arguments[1], encoding: .utf8) {
        for command in arguments.dropFirst(2) {
            let start = ContinuousClock.now
            let result = await Result { try await Router(client: SarvamClient(key: key.trimmingCharacters(in: .whitespacesAndNewlines)), answersIn: .hinglish).look(command, at: .init(app: "Safari", text: text)).actions }
            print(String(format: "%.2f", (ContinuousClock.now - start) / .seconds(1)), command, "->", result)
        }
        return
    }
    guard arguments.count >= 3, let agent = CodingAgent(rawValue: arguments[0]), let picture = try? Data(contentsOf: URL(filePath: arguments[1])) else { return print("See the usage in main.swift") }
    let model = agent.fastest(of: (try? await BackupModel(agent, model: nil)?.models()) ?? [])
    guard let decider = await Decider(agent, model: model) else { return print("\(agent.title) is not installed") }
    await decider.warmUp()
    for command in arguments.dropFirst(2) {
        let start = ContinuousClock.now
        do {
            let plan = try await decider.look(command, at: .init(app: "Safari", picture: picture), state: .init(apps: .init(apps: [])), language: .hinglish)
            print(String(format: "%.2f", (ContinuousClock.now - start) / .seconds(1)), command, "->", plan.actions)
        } catch { print(command, "-> FAILED", error) }
    }
    await decider.stop()
}

private extension Result where Failure == any Error {
    init(_ body: () async throws -> Success) async { do { self = .success(try await body()) } catch { self = .failure(error) } }
}
