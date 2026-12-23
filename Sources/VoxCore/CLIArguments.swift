import Foundation

/// What the user typed after `vox`.
public enum CLIArguments: Equatable {
    case help, version
    case send(CLIRequest.Command, text: String?)

    public struct Mistake: Error, Equatable { public let message: String }

    public static let usage = """
    Control the Vox app from the command line.

    Usage:
      vox run <command>   Run a command as if you had said it
      vox status          Show whether Vox is ready

    Options:
      --json              Print the result as JSON
      --help              Show this help
      --version           Show the version

    Examples:
      vox run "Slack kholo"
      vox run "YouTube pe Arijit ke gaane"
      vox run "Recursion kya hota hai?" --json

    Exit codes:
      0 done   1 failed   2 wrong usage   3 Vox is not running
      4 timed out   5 the user declined   6 setup or permission missing
    """

    public static func parse(_ arguments: [String]) throws(Mistake) -> (CLIArguments, json: Bool) {
        // Everything after "--" is text, even if it starts with a dash.
        let end = arguments.firstIndex(of: "--")
        let options = arguments[..<(end ?? arguments.endIndex)]
        var words: [String] = [], json = false, special: CLIArguments?
        for argument in options {
            switch argument {
            case "--json": json = true
            case "--help", "-h": special = .help
            case "--version": special = .version
            case _ where argument.hasPrefix("-"): throw Mistake(message: "Unknown option \(argument)")
            default: words.append(argument)
            }
        }
        if let end { words += arguments[(end + 1)...] }
        if let special { return (special, json) }
        guard let name = words.first else { throw Mistake(message: "Say what to do, such as: vox run \"Slack kholo\"") }
        let text = words.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        switch name {
        case "help": return (.help, json)
        case "run":
            guard !text.isEmpty else { throw Mistake(message: "Give a command to run, such as: vox run \"Slack kholo\"") }
            guard text.count <= CLIRequest.maxCommandLength else { throw Mistake(message: "Keep the command under \(CLIRequest.maxCommandLength) characters") }
            return (.send(.run, text: text), json)
        case "status":
            guard text.isEmpty else { throw Mistake(message: "vox status takes no text") }
            return (.send(.status, text: nil), json)
        default: throw Mistake(message: "Unknown command \(name)")
        }
    }
}
