import Foundation
import Testing
@testable import VoxCore

private extension ClaudeTurn {
    mutating func line(_ text: String) -> [AgentEvent] { receive(Data(text.utf8)) }
}

@Test func claudeTurnEvents() {
    var turn = ClaudeTurn()
    #expect(turn.line("garbage").isEmpty)
    #expect(turn.line(#"{"type":"unrecognized"}"#).isEmpty)
    #expect(turn.line(#"{"type":"system","subtype":"init","cwd":"/repo","session_id":"abc"}"#) == [.started(sessionID: "abc")])
    #expect(turn.line(#"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Read","input":{"file_path":"/repo/a"}},{"type":"tool_use","name":"Edit","input":{"file_path":"/repo2/b"}},{"type":"tool_use","name":"Grep","input":{"pattern":"xyz"}}]}}"#)
            == [.activity(.reading("a")), .activity(.editing("/repo2/b")), .activity(.searching("xyz"))])
    #expect(turn.line(#"{"type":"assistant","message":{"content":[{"type":"text","text":"Done"}]}}"#) == [.message("Done")])
    let result = #"{"type":"result","subtype":"success","is_error":false,"result":"Done","usage":{"input_tokens":3,"cache_read_input_tokens":7,"cache_creation_input_tokens":5,"output_tokens":11}}"#
    #expect(turn.line(result) == [.finished(.done, TokenUse(input: 15, output: 11))])
    #expect(turn.line(result).isEmpty)
    #expect(turn.end(.failed(.quit)) == nil)
}

@Test func claudePermissionReplies() throws {
    let command = "printf 'a b'\ncat file | grep -F 'hi'"
    let request = PermissionRequest(id: "q", kind: .command(command), reason: "Check")
    for decision in [PermissionDecision.allow, .deny(message: "Never")] {
        var turn = ClaudeTurn()
        let line = #"{"type":"control_request","request_id":"q","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"printf 'a b'\ncat file | grep -F 'hi'","description":"Check","timeout":100,"run_in_background":false}}}"#
        #expect(turn.line(line) == [.needsPermission(request)])
        #expect(turn.answer(PermissionRequest(id: "q", kind: .command("different")), decision) == nil)
        let response = turn.answer(request, decision)
        let answer = try #require(response)
        let object = try #require(JSONSerialization.jsonObject(with: answer.data) as? NSDictionary)
        let original = try #require(JSONSerialization.jsonObject(with: Data(line.utf8)) as? NSDictionary)
        let payload: NSDictionary = decision == .allow ? ["behavior": "allow", "updatedInput": original.value(forKeyPath: "request.input")!] : ["behavior": "deny", "message": "Never"]
        #expect(object == ["type": "control_response", "response": ["subtype": "success", "request_id": "q", "response": payload]] as NSDictionary)
        #expect(turn.answer(request, decision) == nil)
    }
}

@Test func claudeAbortedTurn() {
    for outcome in [AgentOutcome.failed(.quit), .stopped] {
        var turn = ClaudeTurn()
        _ = turn.line(#"{"type":"assistant","message":{"content":[{"type":"thinking"}]}}"#)
        #expect(turn.end(outcome) == .finished(outcome, nil))
        #expect(turn.line(#"{"type":"result","subtype":"success"}"#).isEmpty)
    }
}

@Test func claudeFailures() {
    var limit = ClaudeTurn()
    #expect(limit.line(#"{"type":"result","is_error":true,"result":"You've hit your limit · resets 5pm"}"#) == [.finished(.failed(.limitReached), nil)])
    var login = ClaudeTurn()
    #expect(login.line(#"{"type":"result","is_error":true,"result":"Not logged in · Please run /login"}"#) == [.finished(.failed(.notSignedIn), nil)])
    var crash = ClaudeTurn()
    _ = crash.line(#"{"type":"assistant","error":"rate_limit","message":{"content":[]}}"#)
    #expect(crash.end(.failed(.quit)) == .finished(.failed(.limitReached), nil))
}

@Test func claudeIsolation() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "CLAUDE.md")
    try "project-marker".write(to: file, atomically: true, encoding: .utf8)
    for size in [JobSize.small, .big, .lookUp] {
        let job = AgentJob(size: size, project: size == .lookUp ? nil : Project(folder: folder), sessionID: "abc")
        let args = try ClaudeSession.arguments(job, folder: folder)
        #expect(args.contains("--safe-mode"))
        #expect(args.contains("--strict-mcp-config"))
        #expect(args.contains("--disable-slash-commands"))
        #expect(args.contains(#"{"permissions":{"ask":["Bash"]}}"#))
        #expect(args.suffix(2) == ["--resume", "abc"])
        #expect(args.contains(where: { $0.contains("project-marker") }) == (size == .big))
        #expect(args.contains("--effort") == (size != .big))
        #expect(args.contains("WebSearch") == (size == .lookUp))
    }
    try FileManager.default.removeItem(at: file)
    let outside = folder.deletingLastPathComponent().appending(path: UUID().uuidString)
    try "outside-marker".write(to: outside, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: outside) }
    try FileManager.default.createSymbolicLink(at: file, withDestinationURL: outside)
    let args = try ClaudeSession.arguments(AgentJob(size: .big, project: Project(folder: folder)), folder: folder)
    #expect(!args.contains(where: { $0.contains("outside-marker") }))
}

@Test func claudeSpokenLookup() {
    var turn = ClaudeTurn(lookUp: true)
    #expect(turn.line(#"{"type":"assistant","message":{"content":[{"type":"text","text":"It is warm. It may rain. Extra commentary."}]}}"#) == [.message("It is warm. It may rain.")])
    #expect(turn.line(#"{"type":"result","subtype":"success","result":"It is warm. It may rain. Extra commentary."}"#) == [.finished(.done, nil)])
}

@Test func refusesRequestsItCannotRead() {
    #expect(ClaudeSession.refusal(of: Data(#"{"type":"control_request","request_id":"7","request":{"subtype":"new_thing"}}"#.utf8))?.text.contains(#""request_id":"7""#) == true)
    #expect(ClaudeSession.refusal(of: Data(#"{"type":"system"}"#.utf8)) == nil)
}

@Test func globPatternsStayInTheProject() {
    var turn = ClaudeTurn()
    for (pattern, isPlain) in [("**/*.swift", true), ("../../**", false), ("/etc/*", false)] {
        guard case .needsPermission(let request)? = turn.line(#"{"type":"control_request","request_id":"\#(pattern)","request":{"subtype":"can_use_tool","tool_name":"Glob","input":{"path":"/repo","pattern":"\#(pattern)"}}}"#).first else { Issue.record("no question"); continue }
        #expect((request.kind == .read(path: "/repo")) == isPlain)
    }
}
