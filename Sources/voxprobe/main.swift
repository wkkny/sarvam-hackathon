// Usage: SARVAM_API_KEY=... voxprobe file.wav "typed command" [...]   (16 kHz mono 16-bit WAV)
//        voxprobe decide [claude|codex|openCode] [model]   scores what the coding agent makes of each phrase
//        voxprobe task <claude|codex|openCode> <folder> <small|big> [model=…] [yes|no] "request" ["follow-up"]   does real work there
//        voxprobe look <claude|codex|openCode> window.jpg "question" [...]   asks about a picture of a window
//        SARVAM_API_KEY=... voxprobe look sarvam window.txt "question" [...]   the same, from its text
//        SARVAM_API_KEY=... voxprobe settle   scores changes of mind in dictation, such as "Monday, no, Tuesday"
// Sends each file at speaking speed and prints the transcript, chosen action and timings. Runs nothing.
import Foundation
import os
import VoxCore

if CommandLine.arguments.dropFirst().first == "decide" {
    await measureDecisions(Array(CommandLine.arguments.dropFirst(2)))
    exit(0)
}

if CommandLine.arguments.dropFirst().first == "task" {
    await runTask(Array(CommandLine.arguments.dropFirst(2)))
    exit(0)
}

if CommandLine.arguments.dropFirst().first == "look" {
    await measureLook(Array(CommandLine.arguments.dropFirst(2)))
    exit(0)
}

guard let key = ProcessInfo.processInfo.environment["SARVAM_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
    FileHandle.standardError.write(Data("Set SARVAM_API_KEY\n".utf8))
    exit(2)
}
let client = SarvamClient(key: key)

if CommandLine.arguments.dropFirst().first == "settle" {
    await measureSettling(client, Array(CommandLine.arguments.dropFirst(2)))
    exit(0)
}
// VOX_WORDS="Blaxel,standup=Slack" adds the user's own words.
let words = (ProcessInfo.processInfo.environment["VOX_WORDS"] ?? "").split(separator: ",").compactMap { entry in
    let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
    return parts.first.flatMap { Word($0, shortFor: parts.dropFirst().first) }
}
// VOX_LANGUAGE=tamil sets the language of answers.
let language = ProcessInfo.processInfo.environment["VOX_LANGUAGE"].flatMap(AnswerLanguage.init) ?? .spoken
let book = WordBook(words)
// ELEVENLABS_API_KEY=... listens with ElevenLabs instead.
let elevenLabs = ProcessInfo.processInfo.environment["ELEVENLABS_API_KEY"].map { ElevenLabsClient(key: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
let transcriber = Transcriber(service: elevenLabs ?? client, keyterms: Keyterms.list(for: .scan(), words: words))
let clock = ContinuousClock()
func ms(_ duration: Duration) -> Int { Int(duration / .milliseconds(1)) }

for path in CommandLine.arguments.dropFirst() {
    // Anything that is not a file is routed as typed text.
    guard path.hasSuffix(".wav") else {
        let start = clock.now
        do {
            let plan = try await Router(client: client, answersIn: language).route(book.expand(path))
            print("\(path) -> \(plan.actions)\(plan.missed > 0 ? " MISSED \(plan.missed)" : "") [\(ms(clock.now - start)) ms]")
        } catch {
            print("\(path) -> FAILED \(error) [\(ms(clock.now - start)) ms]")
        }
        try? await Task.sleep(for: .seconds(1.1))
        continue
    }
    let name = URL(filePath: path).deletingPathExtension().lastPathComponent
    do {
        let file = try Data(contentsOf: URL(filePath: path))
        guard let marker = file.range(of: Data("data".utf8)) else { throw VoxError.failed("Not a WAV file") }
        let pcm = Data(file[(marker.upperBound + 4)...])
        let (audio, feed) = AsyncStream.makeStream(of: Data.self)
        async let warm: Void = client.warmUp()
        let speaking = Task {
            for start in stride(from: 0, to: pcm.count, by: 640) {
                feed.yield(pcm.subdata(in: start..<min(start + 640, pcm.count)))
                try? await Task.sleep(for: .milliseconds(19))
            }
            feed.finish()
            return clock.now
        }
        let live = OSAllocatedUnfairLock(initialState: [(ContinuousClock.Instant, String)]())
        let router = GuessingRouter(router: Router(client: client, answersIn: language), words: book)
        let guessing = Task {
            let end = await speaking.value
            if let last = live.withLock({ $0.last }) { await router.prepare(last.1) }
            return end
        }
        let text = try await transcriber.transcribe(audio) { text in live.withLock { $0.append((clock.now, text)) } }
        let heard = clock.now
        let keyUp = await guessing.value
        let (plan, guessed) = try await router.route(text)
        let done = clock.now
        await warm
        let partials = live.withLock { $0 }
        let late = partials.filter { $0.0 > keyUp }.count
        print("\(name): final \(ms(heard - keyUp)) ms, done \(ms(done - keyUp)) ms, guess \(guessed ? "used" : "missed"), late partials \(late) | \(partials.last?.1 ?? "-") | \(book.correct(text)) -> \(plan.actions)")
    } catch {
        print("\(name): FAILED \(VoxError(error).message) [\(error)]")
    }
}
