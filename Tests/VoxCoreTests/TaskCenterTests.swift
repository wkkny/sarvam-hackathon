import Foundation
import os
import Testing
@testable import VoxCore

private final class FakeSession: AgentSession {
    let (events, feed) = AsyncStream.makeStream(of: AgentEvent.self)
    let replies = OSAllocatedUnfairLock(initialState: [String: PermissionDecision]())
    let stopped = OSAllocatedUnfairLock(initialState: false)
    func send(_ prompt: String) async throws { feed.yield(.started(sessionID: "session")) }
    func answer(_ request: PermissionRequest, _ decision: PermissionDecision) async throws { replies.withLock { $0[request.id] = decision } }
    func stop() async { stopped.withLock { $0 = true }; feed.finish() }
    func ask(_ id: String, _ command: String) { feed.yield(.needsPermission(.init(id: id, kind: .command(command)))) }
}

@MainActor private func eventually(_ check: () -> Bool) async throws {
    for _ in 0..<5000 {
        if check() { return }
        await Task.yield()
    }
    try #require(check())
}

private let projects = (0...5).map { Project(folder: URL(filePath: "/tmp/project-\($0)")) }

@MainActor @Test func scheduling() async throws {
    let sessions = projects.map { _ in FakeSession() }
    let center = TaskCenter(open: { _, job in
        guard let project = job.project else { return FakeSession() }
        return sessions[projects.firstIndex(of: project)!]
    }, file: nil)
    func start(_ n: Int, _ size: JobSize) throws -> UUID {
        try center.start(.init(task: "work", size: size, project: projects[n].name), defaultAgent: .claude, projects: projects)
    }
    let ids = try (0...3).map { try start($0, .big) }
    let behind = try start(3, .small)
    _ = try start(4, .small)
    _ = try start(5, .lookUp)
    func state(_ id: UUID) -> AgentTask.State? { center.tasks.first { $0.id == id }?.state }
    try await eventually { center.tasks.filter { $0.state == .working }.count == 5 }
    #expect(state(ids[3]) == .queued)
    #expect(state(behind) == .queued)
    sessions[0].feed.finish()
    try await eventually { state(ids[3]) == .working }
    #expect(state(ids[0]) == .finished(.failed(.quit)))
    #expect(state(behind) == .queued)
    await center.stopAll()
    #expect(center.tasks.allSatisfy { !$0.isActive })
    #expect(sessions.prefix(5).allSatisfy { $0.stopped.withLock { $0 } })
}

@MainActor @Test func permissionsInOrder() async throws {
    let session = FakeSession()
    let center = TaskCenter(open: { _, _ in session }, file: nil)
    var changes = [TaskCenter.Change]()
    center.onChange = { changes.append($0) }
    let id = try center.start(.init(task: "test", size: .big), defaultAgent: .codex, projects: [projects[0]])
    session.ask("0", "git status")
    session.ask("1", "swift test")
    session.ask("1b", "swift test")
    session.ask("2", "git push")
    session.feed.yield(.message("ready"))
    try await eventually { center.latest?.result == "ready" }
    #expect(changes.count == 1)
    #expect(session.replies.withLock { $0["0"] } == .allow)
    #expect(await !center.answer(id, "2", .allow))
    #expect(await !center.answer(UUID(), "1", .allow))
    #expect(await center.answer(id, "1", .allow, forTask: true))
    #expect(await !center.answer(id, "1", .allow))
    #expect(session.replies.withLock { $0["1b"] } == .allow)
    #expect(changes.count == 2)
    #expect(await !center.answer(id, "2", .allow))
    #expect(await center.answer(id, "2", .allow, forTask: true, clicked: true))
    session.ask("3", "swift test")
    session.ask("4", "git push")
    try await eventually { changes.count == 3 }
    #expect(session.replies.withLock { $0["3"] } == .allow)
    #expect(await center.answer(id, "4", .deny(message: "no")))
    session.feed.yield(.finished(.done, nil))
    try await eventually { center.latest?.isActive == false }
    #expect(center.latest?.answered.map(\.allowed) == [true, true, false])
    #expect(changes.last == .finished(id))
}

@MainActor @Test func recoveryAndContinuation() async throws {
    let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let session = FakeSession()
    let center = TaskCenter(open: { _, _ in session }, file: file)
    #expect(throws: TaskCenter.StartError.chooseProject(projects)) {
        try center.start(.init(task: "work", size: .big), defaultAgent: .claude, projects: projects)
    }
    let id = try center.start(.init(task: "work", size: .big, agent: .codex, project: "project 0"), defaultAgent: .claude, projects: projects)
    try await eventually { center.latest?.sessionID != nil }
    let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
    #expect(mode == 0o600)
    let restored = TaskCenter(open: { agent, job in
        #expect(agent == .codex)
        #expect(job.sessionID == "session")
        #expect(job.model == "fast")
        throw AgentFailure.notSignedIn
    }, file: file)
    #expect(restored.latest?.state == .finished(.failed(.quit)))
    await center.stopAll()
    let resumed = try restored.start(.init(task: "again", size: .small), defaultAgent: .claude, projects: projects, models: [.codex: "fast"])
    #expect(resumed == id)
    try await eventually { restored.latest?.state == .finished(.failed(.notSignedIn)) }
    restored.clear()
    #expect(!FileManager.default.fileExists(atPath: file.path))
    #expect(restored.tasks.isEmpty)
}

@MainActor @Test func deadlinesAndResults() async throws {
    let session = FakeSession()
    let center = TaskCenter(open: { _, _ in session }, file: nil, sleep: { _ in })
    var changes = [TaskCenter.Change]()
    center.onChange = { changes.append($0) }
    let id = try center.start(.init(task: "edit", size: .small), defaultAgent: .openCode, projects: [projects[1]])
    try await eventually { changes.contains(.background(id)) && changes.contains(.silent(id)) }
    session.feed.yield(.activity(.editing("a")))
    session.feed.yield(.activity(.editing("a")))
    session.feed.yield(.message("first"))
    session.feed.yield(.message("second"))
    session.feed.yield(.finished(.done, .init(input: 1, output: 2)))
    try await eventually { center.latest?.state == .finished(.done) }
    #expect(center.latest?.changedFiles == ["a"])
    #expect(center.latest?.result == "second")
    #expect(center.status(agent: .openCode)?.tokens?.output == 2)
    #expect(center.status(agent: .claude) == nil)
}

@MainActor @Test func queuedContinuationAndTimeout() async throws {
    let clock = OSAllocatedUnfairLock(initialState: Date())
    let sessions = [FakeSession(), FakeSession(), FakeSession()]
    let jobs = OSAllocatedUnfairLock(initialState: [AgentJob]())
    let center = TaskCenter(open: { _, job in
        jobs.withLock { list in
            list.append(job)
            return sessions[list.count - 1]
        }
    }, file: nil, now: { clock.withLock { $0 } })
    let first = try center.start(.init(task: "a", size: .big), defaultAgent: .claude, projects: [projects[1]])
    let second = try center.start(.init(task: "b", size: .small, continues: true), defaultAgent: .codex, projects: projects)
    #expect(center.latest?.state == .queued)
    try await eventually { center.tasks.last?.state == .working }
    await center.stop(first)
    try await eventually { center.latest?.state == .working }
    #expect(jobs.withLock { $0.last?.sessionID } == "session")
    #expect(center.latest?.agent == .claude)
    await center.stop(second)
    clock.withLock { $0.addTimeInterval(601) }
    let third = try center.start(.init(task: "c", size: .small), defaultAgent: .codex, projects: projects)
    #expect(third != second)
    #expect(center.latest?.agent == .codex)
    #expect(center.latest?.sessionID == nil)
    #expect(center.latest?.project == projects[1])
    await center.stopAll()
}

@MainActor @Test func simultaneousQuestions() async throws {
    let a = FakeSession(), b = FakeSession()
    let center = TaskCenter(open: { _, job in job.project == projects[0] ? a : b }, file: nil)
    var shown = [UUID]()
    center.onChange = { if case .needsPermission(let id, _, _) = $0 { shown.append(id) } }
    let first = try center.start(.init(task: "a", size: .big, project: "project 0"), defaultAgent: .codex, projects: projects)
    let second = try center.start(.init(task: "b", size: .big, project: "project 1"), defaultAgent: .codex, projects: projects)
    a.ask("same", "swift test")
    try await eventually { shown == [first] }
    b.ask("same", "swift test")
    b.feed.yield(.message("waiting"))
    try await eventually { center.latest?.result == "waiting" }
    #expect(await !center.answer(second, "same", .allow))
    #expect(await center.answer(first, "same", .allow, forTask: true))
    #expect(shown == [first, second])
    #expect(b.replies.withLock { $0.isEmpty })
    await center.stop(second)
    #expect(await !center.answer(second, "same", .allow))
    await center.stopAll()
}

@MainActor @Test func withdrawnQuestionMakesRoomForTheNext() async throws {
    let session = FakeSession()
    let center = TaskCenter(open: { _, _ in session }, file: nil)
    var changes = [TaskCenter.Change]()
    center.onChange = { changes.append($0) }
    let id = try center.start(.init(task: "test", size: .big), defaultAgent: .claude, projects: [projects[0]])
    session.ask("1", "swift test")
    session.ask("2", "swift build")
    session.feed.yield(.withdrawn("1"))
    try await eventually { changes.count == 3 }
    #expect(changes[1] == .withdrawn(id))
    #expect(await !center.answer(id, "1", .allow))
    #expect(await center.answer(id, "2", .allow))
    await center.stopAll()
}

@MainActor @Test func tasksWithoutHistoryAreNeverWritten() async throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/tasks.json")
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let center = TaskCenter(open: { _, _ in FakeSession() }, file: file)
    center.isSaved = false
    _ = try center.start(.init(task: "secret", size: .big), defaultAgent: .claude, projects: [projects[0]])
    await center.stopAll()
    #expect(!FileManager.default.fileExists(atPath: file.path))
    center.isSaved = true
    _ = try center.start(.init(task: "open", size: .big, project: projects[1].name), defaultAgent: .claude, projects: projects)
    await center.stopAll()
    let text = try String(contentsOf: file, encoding: .utf8)
    #expect(text.contains("open") && !text.contains("secret"))
}

@MainActor @Test func aLostSessionStartsAfresh() async throws {
    let asked = OSAllocatedUnfairLock(initialState: [String?]())
    let center = TaskCenter(open: { _, job in
        let count = asked.withLock { $0.append(job.sessionID); return $0.count }
        if count == 2 { throw AgentFailure.other("No conversation found") }
        return FakeSession()
    }, file: nil)
    for turn in 1...3 {
        let id = try center.start(.init(task: "go", size: .big, continues: turn > 1), defaultAgent: .claude, projects: [projects[0]])
        if turn != 2 { try await eventually { center.latest?.sessionID == "session" }; await center.stop(id) }
        try await eventually { center.latest?.isActive == false }
    }
    #expect(asked.withLock { $0 } == [nil, "session", nil])
}

@Test func stoppingEndsAProgramThatIgnoresIt() async throws {
    let process = try LineProcess(URL(filePath: "/bin/sh"), ["-c", "trap '' TERM; echo ready; while true; do sleep 0.1; done"], environment: [:])
    for await _ in process.lines { break }
    process.stop()
    for _ in 0..<60 where process.isRunning { try await Task.sleep(for: .milliseconds(100)) }
    #expect(!process.isRunning)
}

@MainActor @Test func aClickCanAnswerAWaitingTaskOutOfTurn() async throws {
    let sessions = [FakeSession(), FakeSession()]
    let center = TaskCenter(open: { _, job in sessions[job.project == projects[0] ? 0 : 1] }, file: nil)
    let ids = try (0...1).map { try center.start(.init(task: "go", size: .big, project: projects[$0].name), defaultAgent: .claude, projects: projects) }
    sessions[0].ask("1", "swift test")
    try await eventually { center.tasks.contains { $0.question != nil } }
    sessions[1].ask("1", "swift build")
    try await eventually { center.tasks.allSatisfy { $0.question != nil } }
    #expect(await !center.answer(ids[1], "1", .allow))
    #expect(await center.answer(ids[1], "1", .allow, clicked: true))
    #expect(sessions[0].replies.withLock { $0.isEmpty })
    #expect(await center.answer(ids[0], "1", .allow))
    await center.stopAll()
}

private extension AgentTask {
    var question: PermissionRequest? { if case .waiting(let request) = state { request } else { nil } }
}

@MainActor @Test func worksWithoutAnyProject() async throws {
    let center = TaskCenter(open: { _, _ in FakeSession() }, file: nil)
    func place(_ request: WorkRequest, _ projects: [Project]) async throws -> Project? {
        _ = try center.start(request, defaultAgent: .claude, projects: projects)
        defer { Task { await center.stopAll() } }
        return center.latest?.project
    }
    #expect(try await place(.init(task: "GitHub username", size: .small, isOnMac: true), projects) == .mac)
    #expect(try await place(.init(task: "fix it", size: .big), []) == .mac)
    #expect(try await place(.init(task: "fix it", size: .big, project: "nowhere"), projects) == .mac)
    // Work on the Mac says nothing about which project is next.
    #expect(throws: TaskCenter.StartError.chooseProject(projects)) { try center.start(.init(task: "fix it", size: .big), defaultAgent: .claude, projects: projects) }
}
