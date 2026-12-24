import Foundation
import VoxCore

/// Gives an agent real work and prints everything it does. Vox's own rules decide what it may do, and `yes` or `no` answers the rest.
func runTask(_ arguments: [String]) async {
    guard arguments.count >= 4, let agent = CodingAgent(rawValue: arguments[0]), let size = JobSize(rawValue: arguments[2]) else { return print("See the usage in main.swift") }
    let project = arguments[1] == "mac" ? Project.mac : Project(folder: URL(filePath: arguments[1]))
    let model = arguments.first { $0.hasPrefix("model=") }.map { String($0.dropFirst(6)) }
    let saysYes = arguments.contains("yes"), start = ContinuousClock.now
    func log(_ text: String) { print(String(format: "%5.1f ", (ContinuousClock.now - start) / .seconds(1)) + text) }
    var sessionID: String?
    for request in arguments.dropFirst(3) where !request.hasPrefix("model=") && !["yes", "no"].contains(request) {
        log("> \(request)")
        do {
            // Each request gets a new process, as in Vox.
            let session = try await AgentLauncher.open(agent, .init(size: size, project: project, model: model, sessionID: sessionID))
            try await session.send(request)
            events: for await event in session.events {
                log("\(event)")
                switch event {
                case .started(let id): sessionID = id
                case .needsPermission(let question):
                    let verdict = PermissionPolicy.verdict(for: question, in: project)
                    log("  \(verdict)\(verdict == .allow ? "" : saysYes ? ", yes" : ", no")")
                    try await session.answer(question, verdict == .allow || saysYes ? .allow : .deny(message: "The user said no."))
                case .finished: break events
                default: break
                }
            }
            await session.stop()
        } catch { log("FAILED \(error)") }
    }
}
