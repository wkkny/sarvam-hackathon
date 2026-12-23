// The `vox` command. A thin client: the app does the work and decides what is allowed.
import Foundation
import VoxCore

func finish(_ reply: CLIReply, json: Bool) -> Never {
    if json {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.keyEncodingStrategy = .convertToSnakeCase
        print(String(decoding: (try? encoder.encode(reply)) ?? Data(), as: UTF8.self))
    } else if let files = reply.files {
        if files.isEmpty { FileHandle.standardError.write(Data("vox: No matching file\n".utf8)) }
        for file in files { print("\(FileMatch.display(file.path))\t\(FileMatch.display(file.type))\t\(file.modified.ISO8601Format())") }
    } else if let results = reply.results {
        for part in results {
            if let error = part.error { FileHandle.standardError.write(Data("vox: \(error.message)\n".utf8)) } else { print(part.message ?? "Done") }
            for match in part.error?.matches ?? [] { FileHandle.standardError.write(Data("  \(FileMatch.display(match))\n".utf8)) }
        }
    } else if let error = reply.error {
        FileHandle.standardError.write(Data("vox: \(error.message)\n".utf8))
        for match in error.matches ?? [] { FileHandle.standardError.write(Data("  \(FileMatch.display(match))\n".utf8)) }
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
        print(reply.transcript ?? reply.message ?? "Done")
    }
    exit(reply.error?.code.exitCode ?? 0)
}

func readDetails(_ path: String) throws -> String {
    let limit = CLIRequest.maxDetailsBytes
    let file: FileHandle
    if path == "-" { file = .standardInput } else {
        guard let opened = FileHandle(forReadingAtPath: path) else { throw CLIArguments.Mistake(message: "Can't read \(path)") }
        file = opened
    }
    guard let data = try? file.read(upToCount: limit + 1) ?? Data() else { throw CLIArguments.Mistake(message: "Can't read \(path)") }
    guard data.count <= limit else { throw CLIArguments.Mistake(message: "Keep the details under \(limit / 1000) KB") }
    guard let text = String(data: data, encoding: .utf8) else { throw CLIArguments.Mistake(message: "The details must be text") }
    return text
}

do {
    let (arguments, json) = try CLIArguments.parse(Array(CommandLine.arguments.dropFirst()))
    switch arguments {
    case .help: print(CLIArguments.usage)
    case .version: print("vox \(CLIRequest.version)")
    case .call(let call):
        var request = CLIRequest(call.command, text: call.text)
        request.details = try call.detailsPath.map(readDetails)
        request.from = call.from ?? CLIArguments.sender(in: ProcessInfo.processInfo.environment)
        request.language = call.language
        request.wait = call.wait
        request.limit = call.limit
        request.timeout = call.timeout
        // A little longer than the app waits, so its answer arrives first.
        let timeout = switch call.command {
        case .status: 5
        // The first search waits while macOS asks the user for access to the folders.
        case .find, .run: 30
        case .ask: call.timeout + 5
        case .say: call.wait ? 600 : 5
        }
        finish(LocalSocket.send(request, timeout: timeout), json: json)
    }
} catch let error as CLIArguments.Mistake {
    let json = CommandLine.arguments.contains("--json")
    finish(.failure(.usage, json ? error.message : "\(error.message)\nRun \"vox --help\" to see how to use it."), json: json)
}
