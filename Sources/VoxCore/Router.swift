import Foundation

/// Everything one command asks for, in the order it was said.
public struct Plan: Equatable, Sendable {
    public static let limit = 5
    public let actions: [Action]
    /// Parts of the command that made no sense, or were over the limit. They are left out, and the user is told.
    public let missed: Int
}

/// Asks the LLM which actions a command means.
public struct Router: Sendable {
    let client: SarvamClient
    let language: AnswerLanguage

    public init(client: SarvamClient, answersIn language: AnswerLanguage = .spoken) {
        self.client = client
        self.language = language
    }

    /// Tested on 23 Dec. Do not switch `tool_choice` to "required": it sometimes returned blank output.
    static func prompt(answersIn language: AnswerLanguage) -> String { """
        You route voice commands on a Mac. Always call a tool. Most commands need exactly one. Only when the user \
        asks for several separate things, call one tool for each, in the order spoken: "open Mail and Notes" is two \
        calls, and "\(exampleCommand)" is open_app and then \(language.tool). Words like "and" or "aur" inside one search or question do not split it. You cannot do anything without a tool, \
        so never say something is done, saved or opened. Anything live or that changes daily is web_search, even if \
        details are missing; never ask a follow-up question.
        """ + language.promptLine }

    private static let exampleCommand = "Mail kholke batao API kya hai"

    /// Worked examples. Without the first, the model often opened the app and dropped the question. Without the
    /// others, it mixed up playing a named song, resuming and skipping.
    private static func example(answersIn language: AnswerLanguage) throws -> [[String: Any]] {
        func call(_ id: String, _ tool: String, _ arguments: [String: String]) throws -> [String: Any] {
            ["id": id, "type": "function", "function": ["name": tool, "arguments": String(decoding: try JSONEncoder().encode(arguments), as: UTF8.self)]]
        }
        var answer = ["text": language.example]
        if language == .spoken { answer["language"] = "hi-IN" }
        return [
            ["role": "user", "content": exampleCommand],
            ["role": "assistant", "content": NSNull(), "tool_calls": [try call("1", "open_app", ["name": "Mail"]), try call("2", language.tool, answer)]],
            ["role": "tool", "tool_call_id": "1", "content": "ok"],
            ["role": "tool", "tool_call_id": "2", "content": "ok"],
            ["role": "user", "content": "Kesariya chala do"],
            ["role": "assistant", "content": NSNull(), "tool_calls": [try call("3", "site_search", ["site": "youtube", "query": "Kesariya"])]],
            ["role": "tool", "tool_call_id": "3", "content": "ok"],
            ["role": "user", "content": "gaana chala do"],
            ["role": "assistant", "content": NSNull(), "tool_calls": [try call("4", "control_media", ["command": MediaCommand.resume.rawValue])]],
            ["role": "tool", "tool_call_id": "4", "content": "ok"],
        ]
    }

    /// Sarvam sometimes returns a tool call with its arguments missing. Asking again usually works.
    public func route(_ command: String) async throws -> Plan {
        if let plan = try await valid({ try await ask(command) }), plan.missed == 0 || plan.actions.count == Plan.limit { return plan }
        return try await ask(command)
    }

    private func valid(_ attempt: () async throws -> Plan) async throws -> Plan? {
        do { return try await attempt() } catch VoxError.invalidReply { return nil }
    }

    private func ask(_ command: String) async throws -> Plan {
        let language = language.answering(command)
        let data = try await client.postJSON("v2/chat/completions", [
            "model": "sarvam-105b-conversations",
            "temperature": 0,
            "max_tokens": 400,
            "parallel_tool_calls": true,
            "tool_choice": "auto",
            "tools": Self.tools(answersIn: language),
            "messages": [
                ["role": "system", "content": Self.prompt(answersIn: language)],
            ] + Self.example(answersIn: language) + [
                ["role": "user", "content": command],
            ],
        ], timeout: 2)
        return try Self.parse(data)
    }

    /// A reply without a tool call is invalid. The model may claim it did something that never happened.
    static func parse(_ data: Data) throws -> Plan {
        struct Reply: Decodable {
            struct Choice: Decodable { let message: Message }
            struct Message: Decodable { let tool_calls: [Call]? }
            struct Call: Decodable { let function: Function }
            struct Function: Decodable { let name: String; let arguments: String }
            let choices: [Choice]
        }
        let calls = (try? JSONDecoder().decode(Reply.self, from: data))?.choices.first?.message.tool_calls ?? []
        var actions: [Action] = [], missed = 0
        for call in calls {
            guard let action = Action(tool: call.function.name, arguments: Data(call.function.arguments.utf8)) else {
                missed += 1
                continue
            }
            // The model sometimes repeats itself.
            guard !actions.contains(action) else { continue }
            if actions.count < Plan.limit { actions.append(action) } else { missed += 1 }
        }
        guard !actions.isEmpty else { throw VoxError.invalidReply }
        return Plan(actions: actions, missed: missed)
    }

    private static func tool(_ name: String, _ description: String, _ properties: [String: Any], _ required: [String]) -> [String: Any] {
        ["type": "function", "function": [
            "name": name,
            "description": description,
            "parameters": ["type": "object", "properties": properties, "required": required],
        ]]
    }

    static func tools(answersIn language: AnswerLanguage) -> [[String: Any]] {
        let string = ["type": "string"]
        var answer: [String: Any] = ["text": ["type": "string", "description": language.instruction]]
        if language == .spoken { answer["language"] = ["type": "string", "description": "language tag of the reply, such as hi-IN or en-IN"] }
        return [
            tool("web_search", "Search the web. Use for places, products, and anything live: scores, news, prices, weather.", ["query": string], ["query"]),
            tool("site_search", "Search one named site", ["site": ["type": "string", "enum": Site.allCases.map(\.rawValue)], "query": string], ["site", "query"]),
            tool("open_app", "Open a Mac app", ["name": string], ["name"]),
            tool("find_file", "Find and open a local file. For files, 'kal' means yesterday.",
                 ["query": string, "type": string, "modified": ["type": "string", "enum": ["today", "yesterday", "any"]]], ["query"]),
            tool("start_focus", "Start a focus session", ["goal": string, "minutes": ["type": "integer"]], ["goal", "minutes"]),
            tool("control_media", "Pause, resume or skip the music or video that is already playing. To play a named song, video or artist, use site_search on youtube instead.",
                 ["command": ["type": "string", "enum": MediaCommand.allCases.map(\.rawValue)]], ["command"]),
            tool("save_for_later", "Save something the user wants to be reminded of later", ["text": ["type": "string", "description": "what to be reminded of"]], ["text"]),
            tool("remember_word", "Learn how to spell a name or word the user teaches you. Not for tasks or reminders.", ["word": string], ["word"]),
            tool(language.tool, "Reply to a general knowledge question that needs no live information", answer, language == .spoken ? ["language", "text"] : ["text"]),
        ]
    }
}
