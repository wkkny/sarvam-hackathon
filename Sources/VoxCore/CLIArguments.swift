import Foundation

/// What the user typed after `vox`.
public enum CLIArguments: Equatable {
    case help, version
    case call(Call)

    public struct Call: Equatable {
        public let command: CLIRequest.Command
        public var text: String?
        /// A file, or "-" for standard input.
        public var detailsPath: String?
        public var from: String?
        public var language: String?
        public var wait = false
        public var limit: Int?
        public var timeout = 120

        public init(_ command: CLIRequest.Command, text: String? = nil) {
            self.command = command
            self.text = text
        }
    }

    public struct Mistake: Error, Equatable {
        public let message: String
        public init(message: String) { self.message = message }
    }

    public static let usage = """
    Control the Vox app from the command line.

    Usage:
      vox ask <question>  Ask the user, and wait for their spoken reply
      vox say <text>      Tell the user something, out loud
      vox run <command>   Run a command as if the user had said it
      vox find <query> [--limit 10]  List files without opening them (1–50)
      vox status          Show whether Vox is ready

    Options for ask and say:
      --details <file>    Longer Markdown text the user can open. Use - for stdin
      --from <name>       Who is asking, such as Claude
      --lang <code>       Language of the text, such as hi-IN. Needed only for an
                          Indian language written in English letters
      --timeout <seconds> ask: how long to wait for a reply (default 120)
      --wait              say: return only when it has been spoken

    Other options:
      --json              Print the result as JSON
      --help              Show this help
      --version           Show the version

    Examples:
      vox ask "Tests pass. Should I deploy to production?"
      vox say "The build finished with 2 warnings." --details report.md
      vox run "Slack kholo"

    Exit codes:
      0 done   1 failed   2 wrong usage   3 Vox is not running
      4 timed out   5 the user dismissed it   6 setup or permission missing
    """

    private static let languages = ["bn", "en", "gu", "hi", "kn", "ml", "mr", "od", "pa", "ta", "te"]

    public static func parse(_ arguments: [String]) throws(Mistake) -> (CLIArguments, json: Bool) {
        var words: [String] = [], json = false, special: CLIArguments?, values: [String: String] = [:], wait = false
        var rest = arguments[...]
        while let argument = rest.popFirst() {
            switch argument {
            case "--json": json = true
            case "--help", "-h": special = .help
            case "--version": special = .version
            case "--wait": wait = true
            case "--details", "--from", "--lang", "--timeout", "--limit":
                guard let value = rest.popFirst() else { throw Mistake(message: "\(argument) needs a value") }
                values[argument] = value
            // Everything after "--" is text, even if it starts with a dash.
            case "--":
                words += rest
                rest = []
            case _ where argument.hasPrefix("-"): throw Mistake(message: "Unknown option \(argument)")
            default: words.append(argument)
            }
        }
        if let special { return (special, json) }
        guard let name = words.first else { throw Mistake(message: "Say what to do, such as: vox run \"Slack kholo\"") }
        if name == "help" { return (.help, json) }
        guard let command = CLIRequest.Command(rawValue: name) else { throw Mistake(message: "Unknown command \(name)") }

        let text = words.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed: Set<String> = switch command {
        case .ask: ["--details", "--from", "--lang", "--timeout"]
        case .say: ["--details", "--from", "--lang"]
        case .find: ["--limit"]
        case .run, .status: []
        }
        if let wrong = values.keys.sorted().first(where: { !allowed.contains($0) }) ?? (wait && command != .say ? "--wait" : nil) {
            throw Mistake(message: "vox \(name) does not take \(wrong)")
        }
        if command == .status {
            guard text.isEmpty else { throw Mistake(message: "vox status takes no text") }
            return (.call(.init(.status)), json)
        }
        guard !text.isEmpty else { throw Mistake(message: "Give vox \(name) some text") }
        guard text.count <= command.maxLength else { throw Mistake(message: "Keep the text under \(command.maxLength) characters\(command == .run || command == .find ? "" : ". Put the rest in --details")") }

        var call = Call(command, text: text)
        if command == .find {
            guard let limit = Int(values["--limit"] ?? "10"), (1...50).contains(limit) else { throw Mistake(message: "--limit must be 1 to 50") }
            call.limit = limit
        }
        call.wait = wait
        call.detailsPath = values["--details"]
        call.from = values["--from"]
        if let value = values["--lang"] {
            let code = value.lowercased().split(separator: "-").first.map(String.init) ?? ""
            guard languages.contains(code) else { throw Mistake(message: "Unknown language \(value). Use one of: \(languages.joined(separator: ", "))") }
            call.language = "\(code)-IN"
        }
        if let value = values["--timeout"] {
            guard let seconds = Int(value), (5...3600).contains(seconds) else { throw Mistake(message: "--timeout must be 5 to 3600 seconds") }
            call.timeout = seconds
        }
        return (.call(call), json)
    }

    /// The agent this is running inside, if it says so. Saves agents from naming themselves.
    public static func sender(in environment: [String: String]) -> String? {
        if environment["CLAUDECODE"] != nil { return "Claude" }
        if environment.keys.contains(where: { $0.hasPrefix("CODEX_") }) { return "Codex" }
        return nil
    }
}

extension CLIRequest.Command {
    public var maxLength: Int {
        switch self {
        case .find, .run, .status: CLIRequest.maxCommandLength
        case .ask: CLIRequest.maxQuestionLength
        case .say: CLIRequest.maxMessageLength
        }
    }
}
