// The `vox` command. A thin client: the app does the work and decides what is allowed.
import Foundation
import VoxCore

func finish(_ reply: CLIReply, json: Bool) -> Never {
    if json {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.keyEncodingStrategy = .convertToSnakeCase
        print(String(decoding: (try? encoder.encode(reply)) ?? Data(), as: UTF8.self))
    } else if let error = reply.error {
        FileHandle.standardError.write(Data("vox: \(error.message)\n".utf8))
        for match in error.matches ?? [] { FileHandle.standardError.write(Data("  \(match)\n".utf8)) }
    } else if let status = reply.status {
        let microphone = switch status.microphone {
        case .allowed: "allowed"
        case .notAsked: "not asked yet"
        case .blocked: "blocked. Turn on Vox in System Settings"
        }
        print("""
        Vox \(status.version) is \(status.activity == .idle ? "running" : status.activity.rawValue)
        Sarvam key   \(status.hasKey ? "saved" : "missing. Add it in Vox's Settings")
        Microphone   \(microphone)
        Shortcut     \(status.shortcut)
        """)
    } else {
        print(reply.message ?? "Done")
    }
    exit(reply.error?.code.exitCode ?? 0)
}

do {
    let (arguments, json) = try CLIArguments.parse(Array(CommandLine.arguments.dropFirst()))
    switch arguments {
    case .help: print(CLIArguments.usage)
    case .version: print("vox \(CLIRequest.version)")
    case .send(let command, let text):
        finish(LocalSocket.send(.init(command, text: text), timeout: command == .status ? 5 : 30), json: json)
    }
} catch {
    let json = CommandLine.arguments.contains("--json")
    finish(.failure(.usage, json ? error.message : "\(error.message)\nRun \"vox --help\" to see how to use it."), json: json)
}
