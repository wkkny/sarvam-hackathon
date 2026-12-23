import Foundation
import Testing
@testable import VoxCore

private func reply(_ name: String, _ arguments: String) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["choices": [["message": ["tool_calls": [["function": ["name": name, "arguments": arguments]]]]]]])
}

@Test func parsesToolCalls() throws {
    #expect(try Router.parse(reply("site_search", #"{ "site": "youtube", "query": "Arijit ke gaane" }"#)) == .siteSearch(.youtube, query: "Arijit ke gaane"))
    #expect(try Router.parse(reply("find_file", #"{"query":"resume","type":"pdf","modified":"yesterday"}"#)) == .findFile(query: "resume", type: "pdf", modified: "yesterday"))
    #expect(try Router.parse(reply("start_focus", #"{"goal":"assignment","minutes":25}"#)) == .startFocus(goal: "assignment", minutes: 25))
}

@Test(arguments: [
    ("web_search", #"{"query":"  "}"#), ("web_search", "[\n  \n"), ("site_search", #"{"site":"evil.example","query":"x"}"#),
    ("start_focus", #"{"goal":"x","minutes":0}"#), ("delete_file", #"{"query":"x"}"#), ("answer", "{}"),
])
func rejectsBadToolCalls(name: String, arguments: String) throws {
    let data = try reply(name, arguments)
    #expect(throws: VoxError.invalidReply) { try Router.parse(data) }
}

@Test func rejectsTextWithoutAToolCall() {
    let data = Data(#"{"choices":[{"message":{"content":"I've saved a reminder."}}]}"#.utf8)
    #expect(throws: VoxError.invalidReply) { try Router.parse(data) }
}

@Test func searchURLsEscapeQueries() {
    #expect(SearchURL.web("c++ & rust?").absoluteString == "https://www.google.com/search?q=c%2B%2B%20%26%20rust?")
    for site in Site.allCases {
        #expect(SearchURL.site(site, "https://evil.example/#a").scheme == "https")
        #expect(SearchURL.site(site, "https://evil.example/").host() != "evil.example")
    }
}

@Test func matchesApps() {
    let names = ["Slack", "Google Chrome", "Google Drive", "Visual Studio Code", "Safari", "Notes", "Notion", "zoom.us"]
    let index = AppIndex(apps: names.map { .init(name: $0, url: URL(filePath: "/Applications/\($0).app")) })
    func found(_ name: String) -> [String] { index.matches(name).map(\.name) }
    #expect(found("slack") == ["Slack"])
    #expect(found("Chrome") == ["Google Chrome"])
    #expect(found("VS Code") == ["Visual Studio Code"])
    #expect(found("zoom") == ["zoom.us"])
    #expect(found("Google") == ["Google Chrome", "Google Drive"])
    #expect(found("Safary") == ["Safari"])
    #expect(found("Instagram").isEmpty)
    #expect(found("").isEmpty)
}

@Test func parsesRealtimeEvents() {
    #expect(RealtimeEvent(json: Data(#"{"event":"transcript.final","text":"Slack kholo.","language":"hi-IN"}"#.utf8)) == .final("Slack kholo."))
    #expect(RealtimeEvent(json: Data(#"{"event":"error","code":"invalid_subscription_key","is_fatal":true}"#.utf8)) == .error("invalid_subscription_key"))
    #expect(RealtimeEvent(json: Data(#"{"event":"session.begin"}"#.utf8)) == nil)
}

@Test func wavHeaderIsCorrect() {
    let wav = Transcriber.wav(Data(count: 3200))
    #expect(wav.count == 3244)
    #expect(wav.prefix(4) == Data("RIFF".utf8))
}

@Test func silenceAndSteadyNoiseAreNotSpeech() {
    func pcm(_ seconds: Double, _ amplitude: (Int) -> Double) -> Data {
        var generator = SystemRandomNumberGenerator()
        var data = Data()
        for i in 0..<Int(seconds * 16_000) {
            let sample = Int16(amplitude(i) * Double.random(in: -1...1, using: &generator))
            withUnsafeBytes(of: sample.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }
    #expect(!Loudness.hasSpeech(Data(count: 48_000)))
    #expect(!Loudness.hasSpeech(Data()))
    #expect(!Loudness.hasSpeech(pcm(1.5) { _ in 600 }))
    // Bursts of sound with gaps, like syllables.
    #expect(Loudness.hasSpeech(pcm(1.5) { $0 / 3200 % 2 == 0 ? 6000 : 100 }))
}

private func events(_ target: Set<ModifierKey>, _ steps: [(Set<ModifierKey>, UInt32, Double)]) -> [HoldDetector.Event] {
    var detector = HoldDetector(target)
    return steps.compactMap { detector.update(pressed: $0.0, presses: $0.1, time: $0.2) }
}

@Test func holdDetectorTellsTalkingFromTyping() {
    let key: Set<ModifierKey> = [.rightOption]
    #expect(events(key, [(key, 0, 0), (key, 0, 0.1), (key, 0, 0.13), (key, 0, 1), ([], 0, 2)]) == [.down, .up])
    // A quick tap, and Option + arrow.
    #expect(events(key, [(key, 0, 0), ([], 0, 0.05)]).isEmpty)
    #expect(events(key, [(key, 0, 0), (key, 1, 0.05), (key, 1, 1), ([], 1, 2)]).isEmpty)
    // A key pressed mid-recording cancels, and nothing restarts until everything is released.
    #expect(events(key, [(key, 0, 0), (key, 0, 0.2), (key, 1, 0.5), (key, 1, 1), ([], 1, 1.1), (key, 1, 2), (key, 1, 2.2)]) == [.down, .interrupted, .down])
    // A larger shortcut that includes the key.
    #expect(events(key, [([.command], 0, 0), ([.command, .rightOption], 0, 0.1), (key, 0, 0.2), (key, 0, 1)]).isEmpty)
    // Two keys rarely land together, and releasing either one ends the hold.
    let pair: Set<ModifierKey> = [.control, .option]
    #expect(events(pair, [([.control], 0, 0), (pair, 0, 0.3), (pair, 0, 0.5), ([.option], 0, 1), ([], 0, 1.1)]) == [.down, .up])
}

@Test func onlySensibleModifiersCanBeHeldAlone() {
    #expect(ModifierKey.canHold([.fn]))
    #expect(ModifierKey.canHold([.rightOption]))
    #expect(ModifierKey.canHold([.control, .option]))
    #expect(!ModifierKey.canHold([.shift]))
    #expect(!ModifierKey.canHold([.command]))
    #expect(!ModifierKey.canHold([]))
}

@Test func suggestsNamesTheUserRepeats() {
    let commands = ["Open Blaxel docs", "Search Blaxel pricing.", "YouTube pe Arijit ke gaane", "YouTube pe Arijit live", "Kal Priya ko call karo", "Search Blaxel pricing"]
    #expect(WordSuggestions.find(in: commands, known: ["YouTube"]) == ["Arijit", "Blaxel"])
    #expect(WordSuggestions.find(in: commands, known: ["arijit", "Blaxel Cloud"]).isEmpty)
}

@Test func wordsAreCleanedAndLimited() {
    #expect(Word("  ") == nil)
    #expect(Word(String(repeating: "a", count: 65)) == nil)
    #expect(Word(" Blaxel ", shortFor: " ")?.shortFor == nil)
    let many = (0..<80).compactMap { Word("w\($0)") }
    let terms = Keyterms.list(for: AppIndex(apps: []), words: many)
    #expect(terms.first == "w0" && terms.contains("YouTube") && terms.count <= 50)
}

@Test func guessesOnlyCountWhenWordsMatch() {
    #expect(GuessingRouter.key("Slack kholo") == GuessingRouter.key("Slack kholo."))
    #expect(GuessingRouter.key("Kalwala resume") != GuessingRouter.key("Kal wala resume"))
    #expect(GuessingRouter.key("Delete it") != GuessingRouter.key("Don't delete it"))
}

@Test func correctsMisheardWords() {
    let book = WordBook([Word("Blaxel")!, Word("Aarohi Deshmukh")!, Word("standup", shortFor: "Slack")!, Word("Priya")!, Word("Kritika")!])
    #expect(book.correct("Open the Blacksal dashboard.") == "Open the Blaxel dashboard.")
    #expect(book.correct("Search for Black Cell.") == "Search for Blaxel.")
    #expect(book.correct("Search for Arohi Deshmukh on YouTube.") == "Search for Aarohi Deshmukh on YouTube.")
    #expect(book.correct("standup kholo") == "standup kholo")
    #expect(book.expand("Standup kholo.") == "Slack kholo.")
}

@Test(arguments: [
    "Slack khol do.", "YouTube pe Arijit ke gaane laga do.", "Kal wala resume PDF kholo.", "Aaj ka cricket score.",
    "Open the BlackRock dashboard.", "black coffee near me", "Pura din kya kiya?", "Focus for twenty five minutes on my assignment.",
    "Baad mein yaad dilana book tickets.", "Open Safari", "stand up comedy",
])
func leavesOtherCommandsAlone(command: String) {
    let book = WordBook(["Blaxel", "Aarohi Deshmukh", "Priya", "Kritika", "Kubernetes", "Sarvam"].compactMap { Word($0) } + [Word("daily", shortFor: "Slack")!])
    #expect(book.expand(command) == command)
}

@Test func answersUseTheChosenLanguage() throws {
    func instruction(_ language: AnswerLanguage) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: Router.tools(answersIn: language))
        return String(decoding: data, as: UTF8.self)
    }
    #expect(try instruction(.spoken).contains("in the user's language"))
    #expect(try instruction(.tamil).contains("answer_in_tamil"))
    #expect(try Router.parse(reply("answer_in_tamil", #"{"text":"வணக்கம்"}"#)) == .answer(text: "வணக்கம்", language: "ta-IN"))
    #expect(try !instruction(.english).contains("in the user's language"))
}

/// WCAG contrast: 4.5 for text, 3 for icons and filled shapes.
@Test func themesAreReadable() {
    func luminance(_ hex: Int) -> Double {
        let parts = [16, 8, 0].map { shift -> Double in
            let value = Double(hex >> shift & 255) / 255
            return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }
    func contrast(_ a: Int, _ b: Int) -> Double {
        let (a, b) = (luminance(a), luminance(b))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
    for theme in Theme.allCases {
        for (mode, shades) in [("light", theme.light), ("dark", theme.dark)] {
            let text = [("ink", shades.ink, shades.canvas), ("ink on wash", shades.ink, shades.wash), ("ink on sidebar", shades.ink, shades.sidebar),
                        ("quiet", shades.quiet, shades.canvas), ("quiet on sidebar", shades.quiet, shades.sidebar), ("faint", shades.faint, shades.canvas),
                        ("good", shades.good, shades.canvas), ("danger", shades.danger, shades.canvas), ("button", shades.onAccent, shades.accent)]
            for (name, front, back) in text { #expect(contrast(front, back) >= 4.5, "\(theme) \(mode) \(name): \(contrast(front, back))") }
            for back in [shades.canvas, shades.wash] { #expect(contrast(shades.accent, back) >= 3, "\(theme) \(mode) accent: \(contrast(shades.accent, back))") }
        }
    }
}

/// Every string in the app must be translated in every language, with the same gaps to fill in.
@Test func interfaceIsFullyTranslated() throws {
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    var keys = Set([VoxError.badKey, .noCredits, .rateLimited, .offline, .noSpeech, .invalidReply, .server(0)].map(\.message))
    keys.insert("Something went wrong")
    let call = /\bL\("([^"]+)"/
    for file in try FileManager.default.contentsOfDirectory(at: root.appending(path: "Sources/VoxApp"), includingPropertiesForKeys: nil) {
        keys.formUnion(try String(contentsOf: file, encoding: .utf8).matches(of: call).map { String($0.1) })
    }
    #expect(keys.count > 100)
    for language in AnswerLanguage.allCases where ![.spoken, .english].contains(language) {
        let file = root.appending(path: "Resources/Languages/\(language.rawValue).json")
        let table = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
        #expect(Set(table.keys) == keys, "\(language) is out of date")
        for (english, text) in table {
            #expect(text.components(separatedBy: "%@").count == english.components(separatedBy: "%@").count, "\(language): \(english)")
        }
    }
}
