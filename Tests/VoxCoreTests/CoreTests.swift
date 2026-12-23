import Foundation
import os
import Testing
@testable import VoxCore

private func reply(_ name: String, _ arguments: String) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["choices": [["message": ["tool_calls": [["function": ["name": name, "arguments": arguments]]]]]]])
}

@Test func parsesToolCalls() throws {
    #expect(try Router.parse(reply("site_search", #"{ "site": "youtube", "query": "Arijit ke gaane" }"#)).actions == [.siteSearch(.youtube, query: "Arijit ke gaane")])
    #expect(try Router.parse(reply("find_file", #"{"query":"resume","type":"pdf","modified":"yesterday"}"#)).actions == [.findFile(query: "resume", type: "pdf", modified: "yesterday")])
    #expect(try Router.parse(reply("site_search", #"{"site":"spotify","query":"Kesariya"}"#)).actions == [.playOnSpotify(query: "Kesariya")])
    #expect(try Router.parse(reply("control_media", #"{"command":"pause"}"#)).actions == [.media(.pause, on: nil)])
    #expect(throws: VoxError.invalidReply) { try Router.parse(reply("control_media", #"{"command":"explode"}"#)) }
    #expect(try Router.parse(reply("start_focus", #"{"goal":"assignment","minutes":25}"#)).actions == [.startFocus(goal: "assignment", minutes: 25)])
}

@Test(arguments: [
    ("web_search", #"{"query":"  "}"#), ("web_search", "[\n  \n"), ("site_search", #"{"site":"evil.example","query":"x"}"#),
    ("start_focus", #"{"goal":"x","minutes":0}"#), ("delete_file", #"{"query":"x"}"#), ("answer", "{}"),
])
func rejectsBadToolCalls(name: String, arguments: String) throws {
    let data = try reply(name, arguments)
    #expect(throws: VoxError.invalidReply) { try Router.parse(data) }
}

@Test func parsesSeveralToolCalls() throws {
    func reply(_ calls: [(String, String)]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["choices": [["message": ["tool_calls": calls.map { ["function": ["name": $0.0, "arguments": $0.1]] }]]]])
    }
    let app = { (name: String) in ("open_app", #"{"name":"\#(name)"}"#) }
    #expect(try Router.parse(reply([app("WhatsApp"), app("Discord")])) == Plan(actions: [.openApp(name: "WhatsApp"), .openApp(name: "Discord")], missed: 0))
    // A repeat runs once. A broken or unknown part is left out and counted.
    #expect(try Router.parse(reply([app("Mail"), app("Mail"), ("open_app", "{}"), ("delete_file", #"{"query":"x"}"#)])) == Plan(actions: [.openApp(name: "Mail")], missed: 2))
    let many = try Router.parse(reply((1...7).map { app("App \($0)") }))
    #expect(many.actions.count == Plan.limit && many.missed == 2)
    #expect(throws: VoxError.invalidReply) { try Router.parse(reply([("open_app", "{}"), ("open_app", "")])) }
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

@Test func noticesSpotifyInEveryScript() {
    for text in ["play it on Spotify", "स्पॉटिफाई पे चलाओ", "স্পটিফাইতে চালাও", "સ્પોટિફાઈ પર", "ಸ್ಪಾಟಿಫೈ ನಲ್ಲಿ", "സ്പോട്ടിഫൈയിൽ", "ସ୍ପଟିଫାଇ ରେ", "ਸਪੌਟੀਫਾਈ ਤੇ", "ஸ்பாட்டிஃபையில்", "స్పాటిఫైలో"] {
        #expect(Router.mentionsSpotify(text), "\(text)")
    }
    for text in ["Kesariya chala do", "play Shape of You", "despacito", "केसरिया चला दो"] { #expect(!Router.mentionsSpotify(text), "\(text)") }
}

@Test func noticesYouTubeInEveryScript() {
    for text in ["play my YouTube video", "you tube pause karo", "यूट्यूब रोको", "ইউটিউব বন্ধ করো", "યુટ્યુબ", "ಯೂಟ್ಯೂಬ್", "യൂട്യൂബ്", "ୟୁଟ୍ୟୁବ", "ਯੂਟਿਊਬ", "யூடியூப் வீடியோ", "యూట్యూబ్‌లో"] {
        #expect(Router.mentionsYouTube(text), "\(text)")
    }
    for text in ["pause", "gaana chala do", "radio tune up karo", "Your tab band karo", "Kesariya chala do"] { #expect(!Router.mentionsYouTube(text), "\(text)") }
}

@Test(arguments: [
    ("gaana chala do", [Action.media(.resume, on: nil)], [Action.media(.resume, on: nil)]),
    ("play my YouTube video", [.media(.resume, on: nil)], [.media(.resume, on: .youtube)]),
    ("YouTube pause karo aur Spotify pe Kesariya chala do", [.media(.pause, on: nil), .playOnSpotify(query: "Kesariya")], [.media(.pause, on: .youtube), .playOnSpotify(query: "Kesariya")]),
    ("Spotify pause karo aur YouTube pe Kesariya chala do", [.media(.pause, on: nil), .siteSearch(.youtube, query: "Kesariya")], [.media(.pause, on: .spotify), .siteSearch(.youtube, query: "Kesariya")]),
    ("Spotify pause karo aur Spotify pe Kesariya chala do", [.media(.pause, on: nil), .playOnSpotify(query: "Kesariya")], [.media(.pause, on: .spotify), .playOnSpotify(query: "Kesariya")]),
    ("YouTube pe Kesariya chala do aur music pause karo", [.siteSearch(.youtube, query: "Kesariya"), .media(.pause, on: nil)], [.siteSearch(.youtube, query: "Kesariya"), .media(.pause, on: nil)]),
    ("Spotify pause karo aur YouTube chala do", [.media(.pause, on: nil), .media(.resume, on: nil)], [.media(.pause, on: .spotify), .media(.resume, on: .youtube)]),
    ("pause karo aur YouTube chala do", [.media(.pause, on: nil), .media(.resume, on: nil)], [.media(.pause, on: nil), .media(.resume, on: .youtube)]),
    ("pause the video that is on YouTube and play", [.media(.pause, on: nil), .media(.resume, on: nil)], [.media(.pause, on: .youtube), .media(.resume, on: .youtube)]),
    ("गाना रोको और यूट्यूब चला दो", [.media(.pause, on: nil), .media(.resume, on: nil)], [.media(.pause, on: nil), .media(.resume, on: .youtube)]),
    ("Spotify pause karo aur agla gaana", [.media(.pause, on: nil), .media(.next, on: nil)], [.media(.pause, on: .spotify), .media(.next, on: .spotify)]),
    ("open Spotify and pause YouTube", [.openApp(name: "Spotify"), .media(.pause, on: nil)], [.openApp(name: "Spotify"), .media(.pause, on: .youtube)]),
    ("Spotify kholo aur gaana chala do", [.openApp(name: "Spotify"), .media(.resume, on: nil)], [.openApp(name: "Spotify"), .media(.resume, on: .spotify)]),
    ("pause karo aur batao YouTube kya hai", [.media(.pause, on: nil), .answer(text: "YouTube ek site hai", language: nil)], [.media(.pause, on: nil), .answer(text: "YouTube ek site hai", language: nil)]),
])
func namesThePlayerEachCommandMeans(command: String, actions: [Action], expected: [Action]) {
    #expect(MediaPlayer.assign(to: actions, in: command) == expected)
}

@Test func theSameCommandForTwoPlayersIsNotARepeat() throws {
    let call = ["function": ["name": "control_media", "arguments": #"{"command":"pause"}"#]]
    let data = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["tool_calls": [call, call]]]]])
    #expect(try Router.parse(data, for: "Spotify aur YouTube dono pause karo").actions == [.media(.pause, on: .spotify), .media(.pause, on: .youtube)])
    #expect(try Router.parse(data, for: "pause karo").actions == [.media(.pause, on: nil)])
}

@Test func spotifySearchStaysASearch() {
    #expect(SearchURL.spotify("Tum Hi Ho").absoluteString == "spotify:search:Tum%20Hi%20Ho")
    #expect(SearchURL.spotify("a:b/?#&").absoluteString == "spotify:search:a%3Ab%2F%3F%23%26")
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

@Test func parsesElevenLabsEvents() throws {
    func event(_ json: String) throws -> ElevenLabsEvent? { try ElevenLabsEvent(json: Data(json.utf8)) }
    #expect(try event(#"{"message_type":"session_started","session_id":"x"}"#) == nil)
    #expect(try event(#"{"message_type":"partial_transcript","text":"Slack"}"#) == .partial("Slack"))
    #expect(try event(#"{"message_type":"committed_transcript","text":""}"#) == .final(""))
    #expect(throws: VoxError.badElevenLabsKey) { try event(#"{"message_type":"auth_error","error":"You must be authenticated to use this endpoint."}"#) }
    #expect(throws: VoxError.noElevenLabsCredits) { try event(#"{"message_type":"quota_exceeded","error":"x"}"#) }
    #expect(throws: VoxError.elevenLabsDown) { try event(#"{"message_type":"something_new","error":"x"}"#) }
}

@Test func elevenLabsRequestsFitItsLimits() throws {
    #expect(ElevenLabsClient.allowed((0..<150).map { "w\($0)" }).count == 100)
    #expect(ElevenLabsClient.allowed((0..<90).map { _ in String(repeating: "a", count: 40) }).count == 25)
    #expect(ElevenLabsClient.allowed([String(repeating: "a", count: 51), "Slack"]) == ["Slack"])
    let client = ElevenLabsClient(key: "test")
    let voice = try #require(Voice(for: "ନମସ୍କାର", language: nil))
    let body = try JSONDecoder().decode([String: String].self, from: #require(client.speechRequest("ନମସ୍କାର", voice: voice).httpBody))
    #expect(body["language_code"] == "or")
}

@Test(arguments: [
    (401, "missing_permissions", VoxError.limitedElevenLabsKey), (401, "quota_exceeded", .noElevenLabsCredits), (400, "invalid_api_key_length", .badElevenLabsKey),
    (401, "", .badElevenLabsKey), (429, "", .rateLimited), (500, "", .elevenLabsDown),
])
func readsElevenLabsErrors(status: Int, reason: String, expected: VoxError) {
    #expect(ElevenLabsClient(key: "test").speechError(status: status, body: Data(#"{"detail":{"status":"\#(reason)"}}"#.utf8)) == expected)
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

@Test func twoHoldsWorkSideBySide() {
    let fn: Set<ModifierKey> = [.fn], option: Set<ModifierKey> = [.rightOption], both = fn.union(option)
    // Whichever is held first goes on, and the second does nothing, even once the first is released.
    for (first, second) in [(fn, option), (option, fn)] {
        let steps: [(Set<ModifierKey>, UInt32, Double)] = [(first, 0, 0), (first, 0, 0.2), (both, 0, 0.5), (both, 0, 1), (second, 0, 1.1), (second, 0, 2), ([], 0, 2.1), (second, 0, 3), (second, 0, 3.2)]
        #expect(events(first, steps) == [.down, .up])
        #expect(events(second, steps) == [.down])
    }
    // Both at once is neither.
    #expect(events(fn, [(both, 0, 0), (both, 0, 1)]).isEmpty && events(option, [(both, 0, 0), (both, 0, 1)]).isEmpty)
    // Typing a symbol with right Option, let go before the next check.
    #expect(events(option, [(option, 0, 0), (option, 0, 0.2), ([], 1, 0.22)]) == [.down, .interrupted])
}

@Test func refusesShortcutsThatOverlap() {
    let space = 49, fn = ShortcutKeys([.fn]), rightOption = ShortcutKeys([.rightOption])
    let clashing: [(ShortcutKeys, ShortcutKeys)] = [
        (fn, fn), (fn, ShortcutKeys([.fn, .control])), (fn, ShortcutKeys([.fn], key: space)), (fn, ShortcutKeys([.fn, .control], key: space)),
        (rightOption, ShortcutKeys([.option], key: space)), (ShortcutKeys([.control, .option]), ShortcutKeys([.control, .option, .shift], key: space)),
        (ShortcutKeys([.control], key: space), ShortcutKeys([.control], key: space)), (ShortcutKeys([.control], key: space), ShortcutKeys([.fn, .control], key: space)),
    ]
    let fitting: [(ShortcutKeys, ShortcutKeys)] = [
        (fn, rightOption), (rightOption, ShortcutKeys([.control, .option], key: space)), (rightOption, ShortcutKeys([.option, .shift])),
        (rightOption, ShortcutKeys([.fn], key: space)), (ShortcutKeys([.control], key: space), ShortcutKeys([.control, .option], key: space)),
        (ShortcutKeys([.control], key: space), ShortcutKeys([.control], key: 36)),
    ]
    for (a, b) in clashing { #expect(a.clashes(with: b) && b.clashes(with: a), "\(a) \(b)") }
    for (a, b) in fitting { #expect(!a.clashes(with: b) && !b.clashes(with: a), "\(a) \(b)") }
}

@Test func correctingWordsKeepsLinesAndPunctuation() {
    let book = WordBook([Word("Blaxel")!, Word("C#")!])
    #expect(book.correct("Hi,\n\n\"Blacksal\" is up.\nUse C#. (blaxel)") == "Hi,\n\n\"Blaxel\" is up.\nUse C#. (Blaxel)")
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
        let data = JSON.array(Router.tools(answersIn: language)).data
        return String(decoding: data, as: UTF8.self)
    }
    #expect(try instruction(.spoken).contains("in the user's language"))
    #expect(try instruction(.tamil).contains("answer_in_tamil"))
    for english in ["What is 2+2?", "What is biryani made of", "What does jugaad mean", "open Notes and tell me the capital of Kerala", "Who wrote the Mahabharata", "Hi there"] {
        #expect(AnswerLanguage.hinglish.answering(english) == .english, "\(english)")
    }
    for other in ["API kya hai", "Capital batao Karnataka ka", "what is recursion samjhao", "रिकर्शन क्या है", "API என்றால் என்ன", "2+2"] {
        #expect(AnswerLanguage.tamil.answering(other) == .tamil, "\(other)")
    }
    #expect(AnswerLanguage.spoken.answering("What is an API") == .spoken)
    #expect(try Router.parse(reply("answer_in_tamil", #"{"text":"வணக்கம்"}"#)) .actions == [.answer(text: "வணக்கம்", language: "ta-IN")])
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
    var keys = Set([VoxError.badKey, .noCredits, .rateLimited, .offline, .noSpeech, .invalidReply, .server(0),
                    .badElevenLabsKey, .noElevenLabsCredits, .limitedElevenLabsKey, .elevenLabsDown].map(\.message))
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

@Test func readsCommandLineArguments() throws {
    #expect(try CLIArguments.parse(["run", "Slack kholo", "--json"]) == (.call(.init(.run, text: "Slack kholo")), true))
    #expect(try CLIArguments.parse(["run", "Slack", "kholo"]) == (.call(.init(.run, text: "Slack kholo")), false))
    #expect(try CLIArguments.parse(["run", "--", "--json", "kya hai"]) == (.call(.init(.run, text: "--json kya hai")), false))
    #expect(try CLIArguments.parse(["status"]) == (.call(.init(.status)), false))
    #expect(try CLIArguments.parse(["run", "--help"]) == (.help, false))
    for wrong in [[], ["run"], ["run", " "], ["status", "now"], ["delete", "x"], ["run", "x", "--force"], ["run", String(repeating: "a", count: 501)],
                  ["run", "x", "--from", "me"], ["say", "x", "--timeout", "9"], ["ask", "x", "--wait"], ["ask", "x", "--timeout", "0"], ["say", "x", "--lang", "fr"], ["ask", "x", "--from"]] {
        #expect(throws: CLIArguments.Mistake.self) { try CLIArguments.parse(wrong) }
    }
}

@Test func readsAgentOptions() throws {
    var ask = CLIArguments.Call(.ask, text: "Deploy now?")
    ask.timeout = 60
    ask.language = "hi-IN"
    ask.from = "Claude"
    ask.detailsPath = "-"
    #expect(try CLIArguments.parse(["ask", "Deploy now?", "--timeout", "60", "--lang", "hi", "--from", "Claude", "--details", "-"]) == (.call(ask), false))
    #expect(CLIArguments.sender(in: ["CLAUDECODE": "1"]) == "Claude")
    #expect(CLIArguments.sender(in: ["HOME": "/"]) == nil)
}

@Test func agentMessagesAreShortAndSafe() throws {
    func message(_ command: CLIRequest.Command, _ text: String, details: String? = nil, from: String? = nil) -> AgentMessage? {
        var request = CLIRequest(command, text: text)
        request.details = details
        request.from = from
        return AgentMessage(request)
    }
    let brief = try #require(message(.say, "Tests pass."))
    #expect(brief.spoken == "Tests pass." && brief.details == nil && brief.sender == AgentMessage.unknownSender)

    let long = "Tests pass. " + String(repeating: "Then something else happened. ", count: 40)
    let say = try #require(message(.say, long))
    #expect(say.spoken.count <= 240 && say.spoken.hasPrefix("Tests pass.") && say.spoken.hasSuffix("."))
    #expect(say.text == say.spoken && say.details?.count == long.count - 1)

    // A question is always shown whole, however much of it is spoken.
    let ask = try #require(message(.ask, String(long.prefix(500))))
    #expect(ask.text.count > 240 && ask.spoken.count <= 240 && ask.details == nil)

    #expect(try #require(message(.say, String(repeating: "word ", count: 100))).spoken.hasSuffix("word…"))
    #expect(try #require(message(.ask, "Delete\u{202E}everything\u{07}?\nNow", from: "Clau\u{200B}de\n")).text == "Deleteeverything? Now")
    #expect(message(.ask, "x", from: "Clau\u{200B}de\n")?.sender == "Claude")
    #expect(message(.say, "ക്ഷ\u{200D}")?.text == "ക്ഷ\u{200D}")
    #expect(message(.say, " \u{200B}\n") == nil)
}

@Test func socketCarriesRequestsAndReplies() async throws {
    // Short, because a socket's path can be at most 103 bytes.
    let folder = "/tmp/vox-test-\(UUID().uuidString.prefix(8))", path = folder + "/vox.sock"
    defer { try? FileManager.default.removeItem(atPath: folder) }
    @Sendable func send(_ request: CLIRequest, timeout: Int = 5) async -> CLIReply {
        await withCheckedContinuation { done in Thread { done.resume(returning: LocalSocket.send(request, to: path, timeout: timeout)) }.start() }
    }
    #expect(await send(.init(.status)).error?.code == .notRunning)

    let cancelled = OSAllocatedUnfairLock(initialState: false)
    let server = try SocketServer(path: path) { request in
        if request.text == "watch" {
            try? await Task.sleep(for: .seconds(3))
            cancelled.withLock { $0 = Task.isCancelled }
        }
        if request.text == "slow" { try? await Task.sleep(for: .seconds(2)) }
        return .init(message: request.text)
    }
    let mode = { (path: String) in try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int }
    #expect(try mode(folder) == 0o700)
    #expect(try mode(path) == 0o600)

    let request = CLIRequest(.run, text: "गाना चलाओ\nplease")
    let reply = await send(request)
    #expect(reply.ok && reply.message == request.text && reply.id == request.id)

    // A slow command does not hold up others, and a client gives up when its time is over.
    async let slow = send(.init(.run, text: "slow"), timeout: 1)
    let start = ContinuousClock.now
    #expect(await send(.init(.run, text: "quick")).message == "quick")
    #expect(ContinuousClock.now - start < .milliseconds(700))
    #expect(await slow.error?.code == .timeout)

    // If the client goes away, its command is cancelled.
    let abandoned = try LocalSocket.connect(to: path)
    try LocalSocket.writeLine(JSONEncoder().encode(CLIRequest(.run, text: "watch")), to: abandoned)
    try await Task.sleep(for: .milliseconds(100))
    #expect(!cancelled.withLock { $0 })
    close(abandoned)
    try await Task.sleep(for: .milliseconds(200))
    #expect(cancelled.withLock { $0 })

    // Nothing but a matching request is accepted.
    for bad in [#"{"version":99,"id":"x","command":"run"}"#, #"{"version":1,"id":"x","command":"delete"}"#, "hello"] {
        let socket = try LocalSocket.connect(to: path)
        try LocalSocket.writeLine(Data(bad.utf8), to: socket)
        #expect(try JSONDecoder().decode(CLIReply.self, from: LocalSocket.readLine(from: socket)).error?.code == .usage)
        close(socket)
    }
    let flood = try LocalSocket.connect(to: path)
    LocalSocket.setTimeout(3, on: flood)
    try? LocalSocket.writeLine(Data(repeating: 65, count: 400_000), to: flood)
    #expect(throws: (any Error).self) { try LocalSocket.readLine(from: flood) }
    close(flood)

    // A second copy must not take over, but a leftover socket file is replaced.
    #expect(throws: (any Error).self) { try SocketServer(path: path) { _ in .init() } }
    #expect(await send(.init(.run, text: "still here")).message == "still here")
    server.stop()
    #expect(await send(.init(.status)).error?.code == .notRunning)
    let leftover = try LocalSocket.open()
    #expect(try LocalSocket.withAddress(path) { bind(leftover, $0, $1) } == 0)
    close(leftover)
    let next = try SocketServer(path: path) { _ in .init(message: "new") }
    #expect(await send(.init(.status)).message == "new")
    next.stop()
}

@Test func picksTheVoiceFromTheScript() {
    #expect(Voice.language(of: "Recursion is a function.", stated: "en-IN") == "en-IN")
    #expect(Voice.language(of: "Recursion ek concept hai.", stated: "hi-IN") == "hi-IN")
    #expect(Voice.language(of: "रिकर्शन एक programming concept है।", stated: "en-IN") == "hi-IN")
    #expect(Voice.language(of: "महाराष्ट्राची राजधानी मुंबई आहे.", stated: "mr-IN") == "mr-IN")
    #expect(Voice.language(of: "ଓଡ଼ିଶାର ରାଜଧାନୀ।", stated: "or-IN") == "od-IN")
    #expect(Voice.language(of: "C'est la vie", stated: "fr-FR") == nil)
    #expect(Voice.language(of: "Hello", stated: nil) == nil)
    // Every answer language has a voice.
    for language in AnswerLanguage.allCases where language != .spoken { #expect(Voice(for: "Vox", language: language.tag) != nil, "\(language)") }
}

@Test func jsonKeepsItsOrderAndIsValid() throws {
    let json: JSON = ["z": "a \"quote\"\n/ हिंदी", "a": 400, "m": [true, nil, 0], "b": [:]]
    #expect(json.text.hasPrefix("{\"z\":"))
    let read = try #require(JSONSerialization.jsonObject(with: json.data) as? [String: Any])
    #expect(read["z"] as? String == "a \"quote\"\n/ हिंदी" && read["a"] as? Int == 400)
}

@Test func tellsLeftAndRightModifiersApart() {
    // Read from a MacBook's keyboard.
    #expect(ModifierKey.held(flags: 0x80140, fn: false) == [.rightOption])
    #expect(ModifierKey.held(flags: 0x100108, fn: false) == [.command])
    #expect(ModifierKey.held(flags: 0x80120, fn: false) == [.option])
    #expect(ModifierKey.held(flags: 0x180150, fn: true) == [.fn, .rightOption, .rightCommand])
    #expect(ModifierKey.held(flags: 0x80000, fn: false) == [.option])
    #expect(ModifierKey.held(flags: 0x100, fn: false).isEmpty)
}

@Test func fileNamesAndDates() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
    let now = try Date("2026-03-09T06:00:00Z", strategy: .iso8601)
    let search = FileSearch("मेरा रिज्यूमे", type: "PDF", modified: "yesterday", now: now, calendar: calendar)
    let day = try #require(search.day)
    #expect(day.duration == 23 * 3600)
    let first = FileMatch(path: "/Resume.pdf", type: "pdf", modified: day.start)
    let later = FileMatch(path: "/Résumé.pdf", type: "pdf", modified: day.end - 1)
    let partial = FileMatch(path: "/old_resume-final.pdf", type: "pdf", modified: day.end - 0.5)
    let today = FileMatch(path: "/Resume.pdf", type: "pdf", modified: day.end)
    #expect(search.ranked([partial, first, today, later]) == [later, first, partial])
    #expect(FileSearch("final wala file OLD document resume").score(partial) != nil)
    #expect(FileSearch("resume", type: "Word").score(first) == nil)
    #expect(FileSearch("resume", modified: "today", now: now, calendar: calendar).ranked([first, today]) == [today])
    #expect(FileSearch("photo", type: "photo").types.contains("jpg"))
    #expect(FileSearch("slides", type: "presentation").types.contains("pptx"))
}

@Test func fileOpeningSafety() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }
    func match(_ name: String) -> FileMatch {
        FileMatch(path: root.appendingPathComponent(name).path, type: "pdf", modified: Date())
    }
    for ext in ["command","app","sh","terminal","webloc","html","svg","pkg","dmg","zip","unknown"] {
        let file = match("test." + ext)
        try Data().write(to: file.url)
        #expect(!file.destination().open)
    }
    let pdf = match("test.pdf")
    try Data().write(to: pdf.url)
    #expect(pdf.destination().open)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: pdf.path)
    #expect(!pdf.destination().open)
    let link = match("link.pdf")
    try fm.createSymbolicLink(at: link.url, withDestinationURL: match("test.sh").url)
    #expect(!link.destination().open)
    #expect(link.destination().url.pathExtension == "sh")
    let alias = match("alias.pdf")
    let bookmark = try match("test.command").url.bookmarkData(options: .suitableForBookmarkFile)
    try URL.writeBookmarkData(bookmark, to: alias.url)
    #expect(!alias.destination().open)
    #expect(alias.destination().url.pathExtension == "command")
}

@Test func findArgumentsAndOutput() throws {
    var call = CLIArguments.Call(.find, text: "my file")
    call.limit = 10
    #expect(try CLIArguments.parse(["find","my","file"]) == (.call(call), false))
    call.limit = 50
    #expect(try CLIArguments.parse(["find","my file","--limit","50","--json"]) == (.call(call), true))
    for bad in [["find"], ["find","x","--limit","0"], ["find","x","--limit","51"], ["run","x","--limit","1"]] {
        #expect(throws: CLIArguments.Mistake.self) { try CLIArguments.parse(bad) }
    }
    let path = "/a\n\u{1b}\t\".pdf"
    #expect(FileMatch.display(path) == "/a\".pdf")
    var reply = CLIReply()
    reply.files = [.init(path: path, type: "pdf", modified: Date())]
    #expect(try JSONDecoder().decode(CLIReply.self, from: JSONEncoder().encode(reply)).files?.first?.path == path)
}

@Test func findsFilesByKindNamedInTheQuery() {
    func file(_ name: String) -> FileMatch { .init(path: "/tmp/\(name)", type: (name as NSString).pathExtension, modified: Date()) }
    let files = ["budget.xlsx", "budget.pdf", "Screenshot 2026-12-24.png", "beach.png"].map(file)
    #expect(FileSearch("budget spreadsheet").ranked(files).map(\.name) == ["budget.xlsx"])
    #expect(FileSearch("screenshot").ranked(files).map(\.name) == ["Screenshot 2026-12-24.png"])
}

@Test func recordingsOnlyShowWhenAskedFor() {
    func file(_ name: String) -> FileMatch { .init(path: "/tmp/\(name)", type: (name as NSString).pathExtension, modified: Date()) }
    let files = ["resume.pdf", "open resume.m4a", "lecture.m4a"].map(file)
    #expect(FileSearch("resume").ranked(files).map(\.name) == ["resume.pdf"])
    #expect(FileSearch("resume recording").ranked(files).map(\.name) == ["open resume.m4a"])
    #expect(FileSearch("resume", type: "audio").ranked(files).map(\.name) == ["open resume.m4a"])
    #expect(FileSearch("lecture").ranked(files).map(\.name) == ["lecture.m4a"])
}

@Test func readsTheBackupModelsReplies() throws {
    #expect(try BackupModel.plan(from: "```json\n{\"calls\":[{\"name\":\"open_app\",\"arguments\":{\"name\":\"Slack\"}}]}\n```", for: "Slack holder").actions == [.openApp(name: "Slack")])
    for wrong in ["", "Sure!", "{\"calls\":[]}", "{\"calls\":[{\"name\":\"run_shell\",\"arguments\":{\"command\":\"ls\"}}]}"] {
        #expect(throws: VoxError.invalidReply) { try BackupModel.plan(from: wrong, for: "x") }
    }
    let files = ["a.pdf", "b.pdf"].map { FileMatch(path: "/tmp/\($0)", type: "pdf", modified: Date()) }
    // Only files Vox found can be chosen.
    #expect(try BackupModel.chosen(from: files, reply: #"{"files":[2,2,9,0,-1,1]}"#).map(\.name) == ["b.pdf", "a.pdf"])
    #expect(throws: VoxError.invalidReply) { try BackupModel.chosen(from: files, reply: "b.pdf") }
}

@Test func plainFileCommandsSkipTheBackupModel() {
    #expect(FileSearch("resume", type: "pdf", modified: "yesterday").covers("Kal wala resume PDF kholo."))
    #expect(FileSearch("resume", type: "pdf").covers("कल वाला resume PDF खोलो।"))
    #expect(!FileSearch("resume").covers("Google ke liye banaya hua resume kholo"))
}

@Test func picksTheFastModel() {
    #expect(CodingAgent.codex.fastest(of: ["gpt-6.3-astra", "gpt-6-luna"]) == "gpt-6-luna")
    #expect(CodingAgent.openCode.fastest(of: ["x/big"]) == "x/big")
    #expect(CodingAgent.claude.fastest(of: []) == nil)
}
