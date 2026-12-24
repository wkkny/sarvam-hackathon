import Foundation

/// Something to do with whatever is already playing.
public enum MediaCommand: String, Sendable, CaseIterable {
    /// Not "play": the model then used it for songs asked for by name.
    case resume = "play_or_resume", pause, next, previous
}

/// A player the user named. Without a name, a command acts on whatever macOS says is current.
public enum MediaPlayer: String, Sendable, CaseIterable {
    case spotify, youtube

    public var name: String {
        switch self {
        case .spotify: "Spotify"
        case .youtube: "YouTube"
        }
    }
}

public enum Action: Equatable, Sendable {
    case webSearch(query: String)
    case siteSearch(Site, query: String)
    case openSite(Site)
    /// A song, artist or playlist to play in the Spotify app.
    case playOnSpotify(query: String)
    case openApp(name: String)
    case findFile(query: String, type: String?, modified: String?)
    case startFocus(goal: String?, minutes: Int)
    case saveForLater(String)
    case rememberWord(Word)
    case media(MediaCommand, on: MediaPlayer?)
    case answer(text: String, language: String?)
    /// A live fact from the internet, said without opening anything.
    case lookUp(query: String)
    case work(WorkRequest)
    /// Nil means the latest task.
    case controlTask(TaskCommand, CodingAgent?)
    /// Needs a look at the window first, which gives other actions.
    case lookAtScreen
    /// A wrong guess would matter, so ask first.
    case askUser(question: String)

    /// The model picks it like a site, which it already does well.
    static let spotify = "spotify"

    /// Nil if the tool is unknown or a required argument is missing, so nothing runs on a half-valid reply.
    init?(tool: String, arguments: Data) {
        guard let args = try? JSONDecoder().decode(Arguments.self, from: arguments) else { return nil }
        func text(_ value: String?) -> String? {
            let value = value?.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        // An answer tool names its language, such as answer_in_telugu.
        if let language = AnswerLanguage.allCases.first(where: { $0 != .spoken && $0.tool == tool }) {
            guard let answer = text(args.text) else { return nil }
            self = .answer(text: answer, language: language.tag)
            return
        }
        switch tool {
        case "web_search":
            guard let query = text(args.query) else { return nil }
            self = .webSearch(query: query)
        case "site_search":
            guard let query = text(args.query) else { return nil }
            if args.site == Self.spotify {
                self = .playOnSpotify(query: query)
            } else if let site = Site.routed.first(where: { $0.id == args.site })?.site {
                self = .siteSearch(site, query: query)
            } else { return nil }
        case "open_app":
            guard let name = text(args.name) else { return nil }
            self = .openApp(name: name)
        case "find_file":
            guard let query = text(args.query) else { return nil }
            self = .findFile(query: query, type: text(args.type), modified: text(args.modified).map(Self.day))
        case "start_focus":
            guard let minutes = args.minutes, (1...480).contains(minutes) else { return nil }
            self = .startFocus(goal: text(args.goal), minutes: minutes)
        case "save_for_later":
            guard let item = text(args.text) else { return nil }
            self = .saveForLater(item)
        case "remember_word":
            guard let word = text(args.word).flatMap({ Word($0) }) else { return nil }
            self = .rememberWord(word)
        case "control_media":
            guard let command = args.command.flatMap(MediaCommand.init) else { return nil }
            // The model is not asked which player. `MediaPlayer.assign` works it out from the command.
            self = .media(command, on: nil)
        case "look_at_screen": self = .lookAtScreen
        case "answer":
            guard let answer = text(args.text) else { return nil }
            self = .answer(text: answer, language: text(args.language))
        default:
            return nil
        }
    }

    /// The model sometimes repeats the spoken day. For files, "kal" always means yesterday.
    private static func day(_ value: String) -> String {
        switch value.lowercased() {
        case "today", "aaj": "today"
        case "yesterday", "kal": "yesterday"
        default: "any"
        }
    }

    private struct Arguments: Decodable {
        let query, site, name, type, modified, goal, text, language, word, command: String?
        let minutes: Int?
    }
}

/// Builds every search URL Vox opens. `Site` holds the addresses. Nothing else in the app creates URLs from user or model text.
public enum SearchURL {
    public static func web(_ query: String) -> URL { make("https://www.google.com/search", "q", query) }

    /// Every character the user said is escaped, so it stays inside the search.
    public static func site(_ site: Site, _ query: String) -> URL {
        guard let results = site.results else { return web("\(query) \(site.name)") }
        let text = query.addingPercentEncoding(withAllowedCharacters: letters) ?? ""
        return URL(string: results.replacing("%@", with: text))!
    }
    private static let letters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")

    /// Opens the search inside the Spotify app.
    public static func spotify(_ query: String) -> URL {
        URL(string: "spotify:search:" + (query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))!
    }

    private static func make(_ base: String, _ key: String, _ value: String) -> URL {
        var parts = URLComponents(string: base)!
        parts.queryItems = [.init(name: key, value: value)]
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url!
    }
}
