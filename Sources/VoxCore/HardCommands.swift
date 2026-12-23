import Foundation

/// What Vox asks the backup model.
extension BackupModel {
    /// Works out a command Sarvam could not. Uses the same tools as `Router`, so it can do nothing more.
    public func route(_ command: String, answersIn language: AnswerLanguage) async throws -> Plan {
        let language = language.answering(command)
        let tools = JSON.array(Router.tools(answersIn: language, spotify: Router.mentionsSpotify(command)))
        let reply = try await ask("""
            \(Router.prompt(answersIn: language))
            Speech recognition may have misheard some words, so go by what the user most likely meant.
            Tools: \(tools.text)
            Reply as {"calls":[{"name":"open_app","arguments":{"name":"Mail"}}]}. If the command makes no sense at all, reply {"calls":[]}.
            Command: \(JSON.string(command).text)
            """)
        return try Self.plan(from: reply, for: command)
    }

    static func plan(from reply: String, for command: String) throws -> Plan {
        // The arguments differ by tool, so they stay as they are until `Action` reads them.
        guard let data = object(in: reply), let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let calls = fields["calls"] as? [[String: Any]] else { throw VoxError.invalidReply }
        return try Router.plan(calls.map { call in
            (call["name"] as? String ?? "", (try? JSONSerialization.data(withJSONObject: call["arguments"] as? [String: Any] ?? [:])) ?? Data())
        }, for: command)
    }

    /// The files the user most likely means, best first. Only files from `files` can come back.
    public func choose(from files: [FileMatch], for command: String, now: Date = Date()) async throws -> [FileMatch] {
        let day = Date.FormatStyle(date: .complete, time: .shortened, locale: Locale(identifier: "en_IN"))
        let list = files.enumerated().map { index, file in
            "\(index + 1). \(JSON.string(file.name).text) in \(JSON.string(FileMatch.display(file.url.deletingLastPathComponent().lastPathComponent)).text), \(file.modified.formatted(.iso8601.year().month().day()))"
        }
        let reply = try await ask("""
            The user asked for a file by voice, in any Indian language or English. Which of these files do they mean? Go by \
            the name, kind, folder and date changed. For files, "kal" means yesterday. Now it is \(now.formatted(day)).
            Reply as {"files":[3,8]}, best first, at most 5. Give one number only when it is clearly the one they mean. If several \
            fit equally well, give them all. If none fits, reply {"files":[]}.
            Command: \(JSON.string(command).text)
            Files:
            \(list.joined(separator: "\n"))
            """)
        return try Self.chosen(from: files, reply: reply)
    }

    static func chosen(from files: [FileMatch], reply: String) throws -> [FileMatch] {
        struct Reply: Decodable { let files: [Int] }
        guard let data = object(in: reply), let numbers = try? JSONDecoder().decode(Reply.self, from: data).files else { throw VoxError.invalidReply }
        var seen = Set<Int>()
        return Array(numbers.filter { files.indices.contains($0 - 1) && seen.insert($0).inserted }.map { files[$0 - 1] }.prefix(5))
    }

    /// Models sometimes put a code fence around the JSON.
    private static func object(in reply: String) -> Data? {
        guard let start = reply.firstIndex(of: "{"), let end = reply.lastIndex(of: "}"), start < end else { return nil }
        return Data(reply[start...end].utf8)
    }
}

extension FileSearch {
    /// Finds files for a command. When the names do not settle it, the backup model looks at the list.
    /// `finished` is false when the user has to confirm.
    public func run(for command: String, backup: BackupModel?) async -> Result {
        let found = await run(limit: 40)
        func listed(_ files: [FileMatch], finished: Bool) -> Result { Result(files: Array(files.prefix(5)), finished: finished, denied: found.denied) }
        guard let backup, found.files.count != 1, !Task.isCancelled else { return listed(found.files, finished: found.finished) }
        if !found.files.isEmpty {
            guard !covers(command), let chosen = try? await backup.choose(from: found.files, for: command), !chosen.isEmpty else { return listed(found.files, finished: found.finished) }
            return listed(chosen, finished: found.finished)
        }
        // No name matches, so the user described the file. Look through the newest ones, but never open a guess.
        let recent = await FileSearch("").run(limit: 300, only: { $0.isOpenable })
        guard !recent.files.isEmpty, let chosen = try? await backup.choose(from: recent.files, for: command), !chosen.isEmpty else { return listed([], finished: found.finished) }
        return listed(chosen, finished: false)
    }
}
