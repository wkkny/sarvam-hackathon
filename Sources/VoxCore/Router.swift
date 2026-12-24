import Foundation

/// Everything one command asks for, in the order it was said.
public struct Plan: Equatable, Sendable {
    public static let limit = 5
    public let actions: [Action]
    /// Parts of the command that made no sense, or were over the limit. They are left out, and the user is told.
    public let missed: Int

    public init(actions: [Action], missed: Int = 0) { self.actions = actions; self.missed = missed }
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
    private static func example(answersIn language: AnswerLanguage, spotify: Bool, youtube: Bool, screen: Bool) -> [JSON] {
        func user(_ text: String) -> JSON { ["role": "user", "content": .string(text)] }
        /// A command's calls, and a result for each.
        func calls(_ calls: [(tool: String, arguments: JSON)], from first: Int) -> [JSON] {
            let ids = calls.indices.map { JSON.string("\(first + $0)") }
            let made = zip(ids, calls).map { ["id": $0, "type": "function", "function": ["name": .string($1.tool), "arguments": .string($1.arguments.text)]] as JSON }
            return [["role": "assistant", "content": nil, "tool_calls": .array(made)]] + ids.map { ["role": "tool", "tool_call_id": $0, "content": "ok"] }
        }
        let examples = spotify || youtube ? (spotify ? spotifyCommands : []) + (youtube ? youtubeCommands : []) + (spotify && youtube ? bothCommands : []) : songCommands + (screen ? screenCommands : [])
        let answer: JSON = language == .spoken ? ["language": "hi-IN", "text": .string(language.example)] : ["text": .string(language.example)]
        var messages = [user(exampleCommand)] + calls([("open_app", ["name": "Mail"]), (language.tool, answer)], from: 1), id = 3
        for example in examples {
            messages += [user(example.command)] + calls(example.calls, from: id)
            id += example.calls.count
        }
        return messages
    }

    private typealias Example = (command: String, calls: [(tool: String, arguments: JSON)])
    private static let songCommands: [Example] = [
        ("Kesariya chala do", [("site_search", ["site": "youtube", "query": "Kesariya"])]),
        ("gaana chala do", [("control_media", ["command": .string(MediaCommand.resume.rawValue)])]),
    ]
    private static let screenCommands: [Example] = [
        ("yeh kya likha hai", [("look_at_screen", .object([]))]),
        ("yeh gaana band karo", [("control_media", ["command": .string(MediaCommand.pause.rawValue)])]),
    ]
    private static let spotifyCommands: [Example] = [
        ("Spotify pe Kesariya chala do", [("site_search", ["site": .string(Action.spotify), "query": "Kesariya"])]),
        ("Spotify kholo", [("open_app", ["name": "Spotify"])]),
        ("Spotify pe gaana chala do", [("control_media", ["command": .string(MediaCommand.resume.rawValue)])]),
        ("Spotify pe agla gaana", [("control_media", ["command": .string(MediaCommand.next.rawValue)])]),
    ]

    /// Used instead of the songs above. Without these, the model searched YouTube for "my YouTube video".
    private static let youtubeCommands: [Example] = [
        ("YouTube pe Kesariya chala do", [("site_search", ["site": "youtube", "query": "Kesariya"])]),
        ("play my YouTube video", [("control_media", ["command": .string(MediaCommand.resume.rawValue)])]),
        ("YouTube chala do", [("control_media", ["command": .string(MediaCommand.resume.rawValue)])]),
        ("YouTube pe Arijit ke gaane chala do", [("site_search", ["site": "youtube", "query": "Arijit ke gaane"])]),
    ]

    /// Naming both, the model otherwise did only the first. Last, because it has two calls.
    private static let bothCommands: [Example] = [
        ("YouTube pause karo aur Spotify chala do", [
            ("control_media", ["command": .string(MediaCommand.pause.rawValue)]), ("control_media", ["command": .string(MediaCommand.resume.rawValue)]),
        ]),
    ]

    /// Spotify is offered only when the user says its name, in any script. Offered always, the model also chose it
    /// for songs that named no app.
    static func mentionsSpotify(_ command: String) -> Bool { !MediaPlayer.spotify.mentions(in: command).isEmpty }

    static func mentionsYouTube(_ command: String) -> Bool { !MediaPlayer.youtube.mentions(in: command).isEmpty }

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
        let spotify = Self.mentionsSpotify(command), youtube = Self.mentionsYouTube(command), screen = ScreenQuestion.isPossible(in: command)
        let data = try await client.postJSON("v2/chat/completions", [
            "model": "sarvam-105b-conversations",
            "temperature": 0,
            "max_tokens": 400,
            "parallel_tool_calls": true,
            "tool_choice": "auto",
            "tools": .array(Self.tools(answersIn: language, spotify: spotify, screen: screen)),
            "messages": .array([["role": "system", "content": .string(Self.prompt(answersIn: language))]]
                + Self.example(answersIn: language, spotify: spotify, youtube: youtube, screen: screen)
                + [["role": "user", "content": .string(command)]]),
        ], timeout: 2)
        return try Self.parse(data, for: command)
    }

    /// A reply without a tool call is invalid. The model may claim it did something that never happened.
    static func parse(_ data: Data, for command: String = "") throws -> Plan {
        struct Reply: Decodable {
            struct Choice: Decodable { let message: Message }
            struct Message: Decodable { let tool_calls: [Call]? }
            struct Call: Decodable { let function: Function }
            struct Function: Decodable { let name: String; let arguments: String }
            let choices: [Choice]
        }
        let calls = (try? JSONDecoder().decode(Reply.self, from: data))?.choices.first?.message.tool_calls ?? []
        return try plan(calls.map { ($0.function.name, Data($0.function.arguments.utf8)) }, for: command)
    }

    static func plan(_ calls: [(tool: String, arguments: Data)], for command: String) throws -> Plan {
        let understood = calls.compactMap { Action(tool: $0.tool, arguments: $0.arguments) }
        var actions: [Action] = [], missed = calls.count - understood.count
        // Players first: "Spotify pause karo aur YouTube bhi" is two pauses, not one repeated.
        for action in MediaPlayer.assign(to: understood, in: command) {
            // The model sometimes repeats itself.
            guard !actions.contains(action) else { continue }
            if actions.count < Plan.limit { actions.append(action) } else { missed += 1 }
        }
        guard !actions.isEmpty else { throw VoxError.invalidReply }
        return Plan(actions: actions, missed: missed)
    }

    private static func tool(_ name: String, _ description: String, _ properties: JSON, _ required: [String]) -> JSON {
        ["type": "function", "function": [
            "name": .string(name),
            "description": .string(description),
            "parameters": ["type": "object", "properties": properties, "required": .array(required.map { .string($0) })],
        ]]
    }

    static func tools(answersIn language: AnswerLanguage, spotify: Bool = false, screen: Bool = false) -> [JSON] {
        let string: JSON = ["type": "string"]
        func oneOf(_ values: [String]) -> JSON { ["type": "string", "enum": .array(values.map { .string($0) })] }
        let text: JSON = ["type": "string", "description": .string(language.instruction)]
        let answer: JSON = language == .spoken
            ? ["language": ["type": "string", "description": "language tag of the reply, such as hi-IN or en-IN"], "text": text]
            : ["text": text]
        return [
            tool("web_search", "Search the web. Use for places, products, and anything live: scores, news, prices, weather.", ["query": string], ["query"]),
            tool("site_search", spotify ? "Search one named site, or play a song on spotify" : "Search one named site",
                 ["site": oneOf(Site.routed.map(\.id) + (spotify ? [Action.spotify] : [])), "query": string], ["site", "query"]),
            tool("open_app", "Open a Mac app", ["name": string], ["name"]),
            tool("find_file", "Find and open a local file. For files, 'kal' means yesterday.",
                 ["query": string, "type": string, "modified": oneOf(["today", "yesterday", "any"])], ["query"]),
            tool("start_focus", "Start a focus session", ["goal": string, "minutes": ["type": "integer"]], ["goal", "minutes"]),
            tool("control_media", "Pause, resume or skip the music or video that is already playing, when the user names no song. To play a named song, video or artist, use site_search on \(spotify ? "spotify" : "youtube") instead.",
                 ["command": oneOf(MediaCommand.allCases.map(\.rawValue))], ["command"]),
            tool("save_for_later", "Save something the user wants to be reminded of later", ["text": ["type": "string", "description": "what to be reminded of"]], ["text"]),
            tool("remember_word", "Learn how to spell a name or word the user teaches you. Not for tasks or reminders.", ["word": string], ["word"]),
            tool(language.tool, "Reply to a general knowledge question that needs no live information", answer, language == .spoken ? ["language", "text"] : ["text"]),
        ] + (screen ? [tool("look_at_screen", "Look at the user's screen, to explain, summarise, translate or answer something about what they see or have selected, such as this page, this error or 'yeh kya hai'", .object([]), [])] : [])
    }
}
