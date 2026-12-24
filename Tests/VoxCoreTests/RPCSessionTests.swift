import Foundation
import Testing
@testable import VoxCore

private extension AgentDialect {
    mutating func line(_ text: String) -> RPCStep { receive(try! JSONSerialization.jsonObject(with: Data(text.utf8)) as! [String: Any]) }
}

private func replies(_ step: RPCStep?) -> [String] { step?.replies.map(\.text) ?? [] }

// The messages are shortened from real ones, recorded on 24 Dec.

@Test func codexTurn() {
    var codex = CodexDialect(thread: "t", folder: "/shop", isSmall: true)
    #expect(codex.prompt("fix it").params.text == #"{"threadId":"t","input":[{"type":"text","text":"fix it"}],"effort":"low"}"#)
    #expect(codex.line(#"{"id":3,"result":{"turn":{"id":"u"}}}"#).events.isEmpty)
    #expect(codex.line(#"{"method":"item/started","params":{"item":{"type":"commandExecution","id":"a","command":"/bin/zsh -lc 'cat cart.py'","commandActions":[{"type":"read","path":"/shop/cart.py"}]}}}"#).events == [.activity(.reading("cart.py"))])
    #expect(codex.line(#"{"method":"item/completed","params":{"item":{"type":"agentMessage","id":"m","text":"Done"}}}"#).events == [.message("Done")])
    _ = codex.line(#"{"method":"thread/tokenUsage/updated","params":{"turnId":"u","tokenUsage":{"last":{"inputTokens":5,"outputTokens":1}}}}"#)
    _ = codex.line(#"{"method":"thread/tokenUsage/updated","params":{"turnId":"u","tokenUsage":{"last":{"inputTokens":7,"outputTokens":2}}}}"#)
    _ = codex.line(#"{"method":"thread/tokenUsage/updated","params":{"turnId":"older","tokenUsage":{"last":{"inputTokens":99,"outputTokens":9}}}}"#)
    #expect(codex.line(#"{"method":"turn/completed","params":{"turn":{"id":"u","status":"completed","error":null}}}"#).events == [.finished(.done, TokenUse(input: 12, output: 3))])
}

@Test func codexAsksBeforeCommands() {
    var codex = CodexDialect(thread: "t", folder: "/shop")
    _ = codex.prompt("go"); _ = codex.line(#"{"id":3,"result":{"turn":{"id":"u"}}}"#)
    func question(_ id: Int, _ extra: String = "", cwd: String = "/shop") -> String {
        #"{"method":"item/commandExecution/requestApproval","id":\#(id),"params":{"kind":"command","itemId":"a","command":"/bin/zsh -lc \"rg -n 'a|b' && touch ~/x\"","cwd":"\#(cwd)"\#(extra)}}"#
    }
    let request = PermissionRequest(id: "0", kind: .command("rg -n 'a|b' && touch ~/x"))
    #expect(codex.line(question(0)).events == [.needsPermission(request)])
    #expect(codex.answer(.init(id: "0", kind: .command("other")), .allow) == nil)
    #expect(replies(codex.answer(request, .allow)) == [#"{"jsonrpc":"2.0","id":0,"result":{"decision":"accept"}}"#])
    #expect(codex.answer(request, .allow) == nil)
    // The sandbox stopped it, so Codex asks to run the same command again.
    #expect(replies(codex.line(question(1, #","approvalId":"sandbox-retry:1""#))) == [#"{"jsonrpc":"2.0","id":1,"result":{"decision":"accept"}}"#])
    // More access than the command needs is a new question, and so is another folder.
    #expect(codex.line(question(2, #","approvalId":"x","additionalPermissions":{"network":{"enabled":true}}"#)).events.count == 1)
    #expect(codex.line(question(3, cwd: "/it's")).events == [.needsPermission(.init(id: "3", kind: .command("cd '/it'\\''s' && rg -n 'a|b' && touch ~/x")))])
    // Codex took back a question, and a no comes with the user's words.
    #expect(codex.line(#"{"method":"serverRequest/resolved","params":{"requestId":2}}"#).events == [.withdrawn("2")])
    let no = codex.answer(.init(id: "3", kind: .command("cd '/it'\\''s' && rg -n 'a|b' && touch ~/x")), .deny(message: "Commit first"))
    #expect(replies(no) == [#"{"jsonrpc":"2.0","id":3,"result":{"decision":"decline"}}"#])
    #expect(no?.next?.params.text.contains("Commit first") == true)
    // Its reply must not look like the end of the turn.
    #expect(codex.line(#"{"id":4,"error":{"code":-32600,"message":"too late"}}"#).events.isEmpty)
    #expect(replies(codex.line(#"{"method":"mcpServer/elicitation/request","id":9,"params":{}}"#)).first?.contains("error") == true)
}

@Test func codexAsksForEachFile() {
    var codex = CodexDialect(thread: "t", folder: "/shop")
    _ = codex.prompt("go"); _ = codex.line(#"{"id":3,"result":{"turn":{"id":"u"}}}"#)
    let change = #"{"type":"fileChange","id":"c","status":"STATUS","changes":[{"path":"/shop/a.py","kind":{"type":"update","move_path":"/etc/b"}}]}"#
    #expect(codex.line(#"{"method":"item/started","params":{"item":\#(change)}}"#).events.isEmpty)
    let first = PermissionRequest(id: "1.0", kind: .edit(path: "/shop/a.py")), second = PermissionRequest(id: "1.1", kind: .edit(path: "/etc/b"))
    let question = #"{"method":"item/fileChange/requestApproval","id":1,"params":{"itemId":"c","reason":null,"grantRoot":null}}"#
    #expect(codex.line(question).events == [.needsPermission(first), .needsPermission(second)])
    #expect(replies(codex.answer(first, .allow)).isEmpty)
    #expect(replies(codex.answer(second, .allow)) == [#"{"jsonrpc":"2.0","id":1,"result":{"decision":"accept"}}"#])
    _ = codex.line(question)
    let no = codex.answer(first, .deny(message: "no"))
    #expect(replies(no) == [#"{"jsonrpc":"2.0","id":1,"result":{"decision":"decline"}}"#])
    #expect(no?.events == [.withdrawn("1.1")])
    #expect(codex.answer(second, .allow) == nil)
    #expect(codex.line(#"{"method":"item/completed","params":{"item":\#(change.replacing("STATUS", with: "declined"))}}"#).events.isEmpty)
    #expect(codex.line(#"{"method":"item/completed","params":{"item":\#(change.replacing("STATUS", with: "completed"))}}"#).events.first == .activity(.editing("a.py")))
}

@Test(arguments: [("usageLimitExceeded", AgentFailure.limitReached), ("unauthorized", .notSignedIn), ("other", .other("Broken"))])
func codexFailures(info: String, failure: AgentFailure) {
    var codex = CodexDialect(thread: "t", folder: "/shop")
    _ = codex.prompt("go")
    _ = codex.line(#"{"method":"error","params":{"willRetry":false,"error":{"message":"Broken","codexErrorInfo":"\#(info)"}}}"#)
    #expect(codex.failure == failure)
    #expect(codex.line(#"{"method":"turn/completed","params":{"turn":{"id":"u","status":"failed","error":{"message":"Broken","codexErrorInfo":"\#(info)"}}}}"#).events == [.finished(.failed(failure), nil)])
}

@Test(arguments: [("/bin/zsh -lc 'git status'", "git status"), (#"/bin/zsh -lc "echo \"a\" \$HOME""#, #"echo "a" $HOME"#), ("/bin/zsh -lc ls", "ls"),
                  ("/bin/zsh -lc 'it'\\''s'", "it's"), ("/bin/zsh -lc 'a' b", "/bin/zsh -lc 'a' b"), ("/bin/zsh -lc 'a' && rm x", "/bin/zsh -lc 'a' && rm x"),
                  ("/bin/zsh -lc \"$X\"", "/bin/zsh -lc \"$X\""), ("rm -c x", "rm -c x"), ("/bin/zsh -lc 'open", "/bin/zsh -lc 'open")])
func codexCommandWrapper(command: String, script: String) { #expect(CodexDialect.script(command) == script) }

@Test func codexIgnoresLooserSettings() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), folder = root.appending(path: "a \"b\"/app")
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: root.appending(path: ".git"), withIntermediateDirectories: true)
    let args = CodexSession.arguments(folder)
    for feature in ["apps", "plugins", "hooks", "multi_agent"] { #expect(args.contains(feature)) }
    // The project, and each folder up to its repository.
    let trust = try #require(args.first { $0.hasPrefix("projects=") })
    for path in [folder.path.replacing("\"", with: "\\\""), root.path] { #expect(trust.contains("\"\(path)\"={trust_level=\"untrusted\"}")) }
}

@Test func openCodeTurn() {
    var agent = OpenCodeDialect(session: "s", folder: "/shop", note: "NOTE")
    #expect(agent.prompt("fix it").params.text.contains(#"fix it\n\nNOTE"#))
    func update(_ text: String) -> String { #"{"method":"session/update","params":{"sessionId":"s","update":\#(text)}}"# }
    #expect(agent.line(update(#"{"sessionUpdate":"agent_message_chunk","messageId":"1","content":{"text":"I'll "}}"#)).events.isEmpty)
    #expect(agent.line(update(#"{"sessionUpdate":"agent_message_chunk","messageId":"1","content":{"text":"look."}}"#)).events.isEmpty)
    let read = #"{"sessionUpdate":"tool_call_update","toolCallId":"c","status":"in_progress","kind":"read","locations":[{"path":"/shop/a.py"}],"rawInput":{"path":"a.py"}}"#
    #expect(agent.line(update(read)).events == [.message("I'll look."), .activity(.reading("a.py"))])
    #expect(agent.line(update(#"{"sessionUpdate":"tool_call_update","toolCallId":"e","status":"in_progress","kind":"edit","rawInput":{"path":"/shop/b.py"}}"#)).events.isEmpty)
    #expect(agent.line(update(#"{"sessionUpdate":"tool_call_update","toolCallId":"e","status":"completed"}"#)).events == [.activity(.editing("b.py"))])
    _ = agent.line(update(#"{"sessionUpdate":"agent_message_chunk","messageId":"2","content":{"text":"Done"}}"#))
    #expect(agent.line(#"{"id":4,"result":{"stopReason":"end_turn","usage":{"inputTokens":10,"cachedReadTokens":5,"outputTokens":4}}}"#).events == [.message("Done"), .finished(.done, TokenUse(input: 15, output: 4))])
}

@Test func openCodeAsks() throws {
    var agent = OpenCodeDialect(session: "s", folder: "/shop")
    func ask(_ id: Int, _ tool: String) -> [PermissionRequest.Kind] {
        agent.line(#"{"id":\#(id),"method":"session/request_permission","params":{"sessionId":"s","toolCall":\#(tool)}}"#).events.compactMap { if case .needsPermission(let request) = $0 { request.kind } else { nil } }
    }
    #expect(ask(0, #"{"kind":"execute","title":"touch a","rawInput":{"command":"touch a","cwd":"/shop"}}"#) == [.command("touch a")])
    #expect(ask(1, #"{"kind":"execute","title":"ls","rawInput":{"command":"ls","workdir":"/Users"}}"#) == [.command("cd '/Users' && ls")])
    #expect(ask(2, #"{"kind":"read","title":"a","locations":[{"path":"/shop/a"}],"rawInput":{"path":"a"}}"#) == [.read(path: "/shop/a")])
    #expect(ask(3, #"{"kind":"search","name":"glob","title":"x","rawInput":{"pattern":"../**"}}"#) == [.other(tool: "glob", input: #"{"pattern":"../**"}"#)])
    #expect(ask(4, #"{"kind":"search","name":"grep","title":"x","rawInput":{"pattern":"/a"}}"#) == [.read(path: "/shop")])
    #expect(ask(5, #"{"kind":"edit","title":"x","content":[{"type":"diff","path":"/etc/a"}],"rawInput":{"path":"/shop/b"}}"#) == [.edit(path: "/shop/b"), .edit(path: "/etc/a")])
    #expect(ask(6, #"{"kind":"other","name":"new_tool","title":"x","rawInput":{}}"#) == [.other(tool: "new_tool", input: "{}")])
    #expect(replies(agent.answer(.init(id: "1", kind: .command("cd '/Users' && ls")), .allow)) == [#"{"jsonrpc":"2.0","id":1,"result":{"outcome":{"outcome":"selected","optionId":"once"}}}"#])
    #expect(replies(agent.answer(.init(id: "0", kind: .command("touch a")), .deny(message: "Commit first"))) == [#"{"jsonrpc":"2.0","id":0,"result":{"outcome":{"outcome":"selected","optionId":"reject"}}}"#])
    // OpenCode ends its turn at a no, so Vox tells it why and lets it finish.
    let next = agent.line(#"{"id":7,"result":{"stopReason":"cancelled"}}"#)
    #expect(next.events.isEmpty)
    #expect(try #require(next.next).params.text.contains("touch a (Commit first)"))
    #expect(agent.line(#"{"id":8,"result":{"stopReason":"cancelled"}}"#).events == [.finished(.stopped, nil)])
    #expect(agent.line(#"{"id":9,"error":{"code":-32603,"message":"Internal error","data":{"message":"Rate limit exceeded"}}}"#).events == [.finished(.failed(.limitReached), nil)])
}

@Test func openCodeDeniesByDefault() {
    let config = OpenCodeSession.config(.init(size: .small, project: nil), folder: URL(filePath: "/shop")).text
    #expect(config.contains(#""default_agent":"vox-task""#))
    #expect(config.contains(#""vox-task":{"mode":"primary","permission":{"*":"deny","read":"ask""#))
    #expect(!config.contains("allow\""))
}
