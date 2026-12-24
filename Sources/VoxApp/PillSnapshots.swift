#if DEBUG
import SwiftUI
import VoxCore

/// Draws every pill state to PNG files: `VoxApp -renderPill <folder>`.
enum PillSnapshots {
    static func write(to folder: URL) {
        let choices = ["Google Chrome", "Google Drive", "Google Docs"].map { Choice(title: $0, detail: "App") {} }
        func app(_ name: String) -> ResultLine { .opened(.init(name: name, url: URL(filePath: "/System/Applications/\(name).app"))) }
        func cached(_ line: ResultLine) -> ResultLine {
            var line = line
            if let site = line.site, let image = SiteIcon.cached(site) { line.icon = NSImage(cgImage: image, size: .zero) }
            return line
        }
        var states: [(String, PillState)] = [
            ("gmail", .result(cached(.opened(Site.named("Gmail")!)), nil)),
            ("1-listening", .listening(isReady: true)), ("2-live", .live("YouTube pe Arijit ke gaane laga do")),
            ("3-long", .live("Mujhe kal shaam wali meeting ke notes chahiye aur uske baad wala budget sheet bhi kholo please, jo maine Priya ke saath banaya tha")),
            ("4-result", .result(.site, "Searched YouTube", .milliseconds(312))),
            ("5-answer", .answer("रिकर्शन एक ऐसी तकनीक है जिसमें कोई फंक्शन खुद को ही कॉल करता है, जब तक कोई बेस केस न आ जाए।", to: "Recursion kya hota hai?")),
            ("6-choices", .choices("Which app?", choices)), ("7-offer", .offer("No app called Instagram", Choice(title: "Search the web") {})),
            ("8-failure", .failure("Didn't catch that")), ("9-app", .result(app("Notes"), .milliseconds(148))),
            ("12-several", .summary([app("Notes"), app("Calculator")], .milliseconds(212))),
            ("13-with-answer", .summary([app("Calculator"), .init(kind: .answer, text: "Recursion ek technique hai jismein function khud ko call karta hai.")], .milliseconds(301))),
            ("14-mixed", .summary([app("Notes"), cached(.searched(.youtube, "Arijit Singh")), .init(kind: .media, text: "Paused", media: .pause), .init(kind: .later, text: "Saved for later", label: "Book the train tickets for Diwali before the prices go up"), .init(kind: .web, text: "Searched the web", label: "weather"), app("Mail")], .milliseconds(240))),
            ("15-one-failed", .summary([app("Notes"), .init(kind: .app, text: L("No app called %@", "Instagram"), isFailure: true)], .milliseconds(198))),
            ("16-two-answers", .summary([.init(kind: .answer, text: "2 + 2 is 4."), .init(kind: .answer, text: "The capital of Assam is Dispur.")], .milliseconds(260))),
            ("10-later", .result(.later, "Saved for later", .milliseconds(274))), ("11-web", .result(.web, "Searched the web", .milliseconds(291))),
            ("30-dictating", .listening(isReady: true)), ("31-dictating-live", .live("Kal ki meeting shaam 5 baje kar dete hain, theek hai?")),
            ("32-dictating-long", .live("Hi Priya, kal shaam wali meeting ke notes bhej raha hoon, uske baad budget sheet bhi dekh lena please, jo humne saath mein banaya tha")),
            ("33-pasted", .result(.dictation, L("Pasted"), .milliseconds(184))), ("34-copied", .result(.dictation, L("Copied"), .milliseconds(171))),
            ("35-copied-permission", .notice(.dictation, L("Copied"), help: L("To paste, allow Vox under Accessibility in System Settings."))),
        ]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for command in MediaCommand.allCases {
            for suffix in ["", " · Spotify"] {
                let line = ResultLine(kind: .media, text: command.title + suffix, media: command)
                states.append(("media-\(command.rawValue)\(suffix.isEmpty ? "" : "-player")", .result(line, nil)))
            }
        }
        writeAgents(to: folder)
        let motion = PillModel()
        motion.state = .summary([app("Notes"), .init(kind: .media, text: "Next", media: .next),
                                 .init(kind: .media, text: "Paused", media: .pause)], nil)
        draw(motion, to: folder.appending(path: "motion.png"), frames: true)

        for (name, state) in states {
            let model = PillModel()
            model.level = -22
            model.isDictating = name.contains("dictating")
            model.state = state
            let renderer = ImageRenderer(content: PillView(model: model).environment(\.staticResult, true).frame(width: 520, height: 230).background(Color(white: 0.85)))
            renderer.scale = 2
            guard let image = renderer.cgImage,
                  let png = NSBitmapImageRep(cgImage: image).converting(to: .sRGB, renderingIntent: .default)?.representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: folder.appending(path: "\(name).png"))
        }
        writeTasks(to: folder)
    }

    private static func writeAgents(to folder: URL) {
        func message(_ command: CLIRequest.Command, _ text: String, from: String?, details: String? = nil) -> AgentMessage {
            var request = CLIRequest(command, text: text)
            request.from = from
            request.details = details
            return AgentMessage(request)!
        }
        let report = "## What changed\n\nThe **login** page now uses `Session`. See [the docs](https://example.com).\n\n- 41 tests pass\n- 2 warnings\n  - one is old\n\n```\nswift test --parallel\n```\n\n1. Merge it\n2. Deploy"
        let ask = message(.ask, "Tests pass. Should I deploy to production?", from: "Claude")
        let states: [(String, AgentMessage, expanded: Bool, reply: String?)] = [
            ("20-ask", ask, false, nil), ("21-reply", ask, false, "Haan, kar do"), ("22-say", message(.say, "The build finished with 2 warnings.", from: "ChatGPT", details: report), false, nil),
            ("23-expanded", message(.ask, "Which of these should I merge first?", from: "Build bot", details: report), true, nil),
            ("24-longest", message(.ask, String(repeating: "This is a long question. ", count: 20), from: nil, details: report), true, nil),
        ]
        for (name, message, isExpanded, reply) in states {
            let model = PillModel()
            model.shortcut = "fn"
            model.level = -22
            model.isExpanded = isExpanded
            model.replyingTo = reply == nil ? nil : message
            model.state = reply.map { .live($0) } ?? .agent(message)
            draw(model, to: folder.appending(path: "\(name).png"))
        }
        // The app has settled the shortcut for this Mac by now. Start again, as someone new to Vox.
        print("this Mac", TalkShortcut.saved(for: .command).description)
        UserDefaults.standard.removeObject(forKey: "talkShortcut")
        let trigger = TalkTrigger()
        print("new user", TalkShortcut.saved(for: .command).description)
        let appModel = AppModel(library: Library(file: nil), setup: ShortcutSetup(trigger: trigger, for: .command), dictation: ShortcutSetup(trigger: trigger, for: .dictation), pill: PillModel(), hasKey: true, micStatus: .authorized)
        let window = MainWindow.make(appModel)
        window.appearance = NSAppearance(named: .darkAqua)
        window.setFrameOrigin(.init(x: -5000, y: -5000))
        window.orderFrontRegardless()
        appModel.reading = HistoryItem(command: "The build finished with 2 warnings.", kind: .agent, outcome: "Claude", sender: "Claude", details: report)
        RunLoop.main.run(until: .now + 0.7)
        if let view = window.contentView?.superview, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "25-message.png"))
        }
        window.orderOut(nil)
    }

    /// In a window, because scrolling text is not drawn by ImageRenderer.
    private static func draw(_ model: PillModel, to file: URL, frames: Bool = false) {
        let view = NSHostingView(rootView: PillView(model: model).background(Color(white: 0.85)))
        let window = NSWindow(contentRect: .init(x: -5000, y: -5000, width: 520, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderFrontRegardless()
        if frames {
            let start = Date()
            for time in [30, 70, 110, 170, 260, 380] {
                RunLoop.main.run(until: start.addingTimeInterval(Double(time) / 1000))
                guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: rep)
                let frame = file.deletingLastPathComponent().appending(path: "frame-\(time).png")
                try? rep.representation(using: .png, properties: [:])?.write(to: frame)
            }
        }
        RunLoop.main.run(until: .now + 0.5)
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
        window.orderOut(nil)
    }

    private static let vox = Project(folder: URL(filePath: "/Users/me/Code/vox"))
    private static let longProject = Project(folder: URL(filePath: "/Users/me/Code/customer-portal-frontend-redesign-2026-experimental"))
    private static let tests = PermissionRequest(id: "1", kind: .command("swift test --parallel"), reason: "Run the tests")
    private static let longCommand = "find . -name '*.swift' -not -path './.build/*' -print0 | xargs -0 grep -n 'LoginSession' | " + (1...9).map { "sed -e 's/session_\($0)/token_\($0)/g' -e '/^ *$/d' | " }.joined()
        + "sort --unique > /tmp/vox-login-report.txt && curl --fail --silent --data-binary @/tmp/vox-login-report.txt https://reports.example.com/upload/LAST"

    private static let taskReport = "## What changed\n\nThe **login** page now refreshes its `Session` before it checks the password.\n\n- Fixed the expired token\n- Added a test for it\n\n```\nswift test --parallel\n```\n\nAll 41 tests pass."
    /// One of each kind, newest first.
    private static var tasks: [AgentTask] {
        func ago(_ minutes: Double) -> Date { .now.addingTimeInterval(-minutes * 60) }
        return [
            .init(agent: .claude, project: vox, size: .big, request: "Login ka bug theek karo aur tests chala do", state: .working, activity: .editing("/Users/me/Code/vox/Sources/VoxApp/LoginSession.swift"), started: ago(1.4)),
            .init(agent: .codex, project: longProject, size: .big, request: "Is branch ko review karo, aur batao ki kya production mein bhejne se pehle kuch aur theek karna chahiye, khaas kar payment wale page par, jahan pichhle hafte do baar error aaya tha", state: .waiting(tests), started: ago(6)),
            .init(agent: .claude, project: vox, size: .big, request: "Dark mode add karo", state: .queued, started: ago(6.5)),
            .init(agent: .claude, project: vox, size: .big, request: "Session expire hone wala bug theek karo", state: .finished(.done), sessionID: "b1c2", result: taskReport, summary: "Login bug theek ho gaya, aur saare 41 tests pass ho gaye.",
                  changedFiles: ["/Users/me/Code/vox/Sources/VoxApp/LoginSession.swift", "Tests/LoginTests.swift"], answered: [.init(request: tests, allowed: true), .init(request: .init(id: "2", kind: .command(longCommand)), allowed: false)],
                  tokens: .init(input: 47_200, output: 1_900), started: ago(40), ended: ago(36.2)),
            .init(agent: .openCode, project: vox, size: .small, request: "fn key kaunsi file mein hai?", state: .finished(.failed(.quit)), sessionID: "b1c2", started: ago(75), ended: ago(74.9)),
            .init(agent: .claude, project: nil, size: .lookUp, request: "Aaj ka cricket score kya hai?", state: .finished(.stopped), started: ago(3000), ended: ago(2999)),
        ]
    }

    private static func writeTasks(to folder: URL) {
        func task(_ state: AgentTask.State, _ project: Project = vox, agent: CodingAgent = .claude, summary: String? = nil, result: String? = nil) -> AgentTask {
            .init(agent: agent, project: project, size: .big, request: "", state: state, result: result, summary: summary)
        }
        func ask(_ kind: PermissionRequest.Kind, _ reason: String? = nil) -> PermissionRequest { .init(id: "1", kind: kind, reason: reason) }
        var running = tasks[0]
        running.activity = .running("swift test --parallel --filter LoginSessionTests\n  --enable-code-coverage")
        let long = AgentTask(agent: .openCode, project: longProject, size: .big, request: "", state: .working, activity: .searchingWeb("how to refresh an expired session token in SwiftUI"))
        let summary = String(repeating: "The login page now refreshes its session before it checks the password, and all of the tests pass. ", count: 7)
        let figma = InstalledApp(name: "Notes", url: URL(filePath: "/System/Applications/Notes.app"))
        let states: [(String, PillState, [AgentTask])] = [
            ("40-task", .tasks, [running]), ("41-tasks", .tasks, tasks), ("42-task-long", .tasks, [long] + tasks.prefix(2)), ("43-task-waiting", .tasks, [tasks[1]]),
            ("44-permission", .permission(tasks[0], tests, needsClick: false), []),
            ("45-permission-click", .permission(tasks[0], ask(.command("git push --force origin main"), "Publish the fix"), needsClick: true), []),
            ("46-permission-long", .permission(long, ask(.command(longCommand), "Collect every use of the login session and send the report to the team, so that it can be checked before the release"), needsClick: true), []),
            ("47-permission-tool", .permission(tasks[1], ask(.other(tool: "mcp__linear__create_issue", input: "{\"title\": \"Login fails\"}")), needsClick: false), []),
            ("48-permission-hidden", .permission(tasks[0], ask(.command("echo safe\u{202E}lmth.x mr\u{1B}[8m; ls")), needsClick: false), []),
            ("49-permission-file", .permission(tasks[0], ask(.read(path: "/Users/me/.ssh/config")), needsClick: false), []),
            ("50-result", .taskResult(tasks[3]), []), ("51-result-long", .taskResult(task(.finished(.done), longProject, summary: summary)), []),
            ("52-result-failed", .taskResult(task(.finished(.failed(.quit)))), []),
            ("53-result-failed-long", .taskResult(task(.finished(.failed(.other("API Error: 529 Overloaded"))), longProject, agent: .codex, summary: "2 of the 41 tests fail.")), []),
            ("54-result-plain", .taskResult(task(.finished(.done), result: "The **fn** key is handled in `Shortcuts.swift`.")), []),
            ("55-open-app", .confirm(figma) {}, []), ("56-open-app-choices", .choices(L("Open %@?", "Notes"), [Choice(title: "Yes") {}, Choice(title: "No") {}]), []),
            ("57-answering", .live("Haan, kar do"), []),
        ]
        for (name, state, tasks) in states {
            let model = PillModel()
            model.shortcut = "Right ⌥"
            model.level = -22
            model.tasks = tasks
            model.isSpeaking = name == "50-result"
            model.answering = name == "57-answering" ? running : nil
            model.state = state
            draw(model, to: folder.appending(path: "\(name).png"))
        }
        // The folder name tries to run something. Check the quoting by eye.
        print(TerminalSession.script(URL(filePath: "/usr/local/bin/claude"), .claude, session: "b1c2-d3", in: URL(filePath: "/tmp/it's $(touch x); `y`")) ?? "none")
        print("bad session", TerminalSession.script(URL(filePath: "/bin/x"), .codex, session: "--yolo", in: vox.folder) ?? "refused")
    }

    /// Draws the window at each step of changing the shortcut, by sending it key events directly.
    static func writeSetup(to folder: URL) {
        let saved = HoldPurpose.allCases.map { ($0, TalkShortcut.saved(for: $0)) }
        defer { for (purpose, shortcut) in saved { shortcut.save(for: purpose) } }
        let trigger = TalkTrigger()
        let dictation = ShortcutSetup(trigger: trigger, for: .dictation)
        var setup = ShortcutSetup(trigger: trigger, for: .command)
        func key(_ type: NSEvent.EventType, _ code: UInt16, _ flags: NSEvent.ModifierFlags, _ text: String = "") {
            let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                         characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!
            _ = setup.handle(event)
        }
        func shot(_ name: String) {
            let view = NSHostingView(rootView: ShortcutSetupView(setup: setup).padding(24).frame(width: 600).font(TextRole.body.font).foregroundStyle(Color.ink).background(Color.canvas).fixedSize(horizontal: false, vertical: true))
            let window = NSWindow(contentRect: .init(origin: .init(x: -4000, y: -4000), size: view.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            window.orderFrontRegardless()
            RunLoop.main.run(until: .now + 0.4)
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "setup-\(name).png"))
            window.orderOut(nil)
            print(name, setup.step, setup.held, setup.shortcut.description, setup.problem ?? "")
        }
        shot("1-idle")
        setup.record()
        key(.flagsChanged, 56, .shift); key(.flagsChanged, 56, [])
        shot("2-rejected")
        key(.flagsChanged, 59, .control); key(.flagsChanged, 58, [.control, .option])
        shot("3-holding")
        key(.keyDown, 49, [.control, .option], " "); key(.keyUp, 49, [.control, .option], " ")
        key(.flagsChanged, 58, .control); key(.flagsChanged, 59, [])
        print("combination", setup.step, setup.shortcut.description)
        setup.record()
        key(.flagsChanged, 61, .option); key(.flagsChanged, 61, [])
        shot("4-clash")
        key(.flagsChanged, 63, .function); key(.flagsChanged, 63, [])
        shot("4-trying")
        print("test press handled", setup.handleTestPress())
        shot("5-worked")
        setup.record()
        key(.keyDown, 0, [], "a"); key(.keyUp, 0, [], "a")
        print("letter", setup.step, setup.problem ?? "")
        key(.flagsChanged, 55, .command); key(.keyDown, 49, .command, " "); key(.keyUp, 49, .command, " "); key(.flagsChanged, 55, [])
        print("cmd-space", setup.step, setup.problem ?? "")
        key(.keyDown, 53, [], "\u{1B}")
        print("escape", setup.step, setup.shortcut.description)

        trigger.set(.modifiers([.fn]), for: .command)
        setup = dictation
        shot("6-dictation")
        setup.record()
        key(.flagsChanged, 63, .function); key(.flagsChanged, 63, [])
        shot("7-dictation-clash")
        key(.keyDown, 53, [], "\u{1B}")
        setup.turn(on: false)
        shot("8-dictation-off")
        print("off", trigger.shortcut(for: .dictation) == nil)
        setup.turn(on: true)
        print("on", trigger.shortcut(for: .dictation)?.description ?? "none")
    }

    /// Draws every page with made-up data. Never reads the user's own library or key.
    /// Add `-appLanguage tamil` to draw them in another language.
    static func writePages(to folder: URL) {
        let samples: [(String, HistoryItem.Kind, String, Int?, Double)] = [
            ("YouTube pe Arijit ke gaane laga do", .site, "Searched YouTube", 162, 4), ("Slack kholo", .app, "Opened Slack", 148, 11),
            ("Recursion kya hota hai?", .answer, "रिकर्शन एक ऐसी तकनीक है जिसमें कोई फंक्शन खुद को ही कॉल करता है, जब तक कोई बेस केस न आ जाए।", 338, 26),
            ("Kal ki meeting shaam 5 baje kar dete hain, theek hai?", .dictation, L("Pasted"), 184, 33), ("Search Blaxel pricing", .web, "Searched the web", 291, 41), ("Baad mein yaad dilana, book tickets", .later, "Saved for later", 274, 58),
            ("Open the Blaxel dashboard", .unknown, "No app called Blaxel", nil, 1500), ("YouTube pe Arijit live", .site, "Searched YouTube", 155, 1530),
        ]
        AgentSettings.shared.makeUp(installed: [.claude, .codex], [.claude: .ready, .codex: .failed(.notSignedIn)], models: ["sonnet", "haiku", "opus"])
        for (name, isEmpty) in [("full", false), ("light", false), ("empty", true)] {
            let library = Library(file: nil)
            if !isEmpty {
                for sample in samples.reversed() {
                    library.record(.init(date: .now.addingTimeInterval(-sample.4 * 60), command: sample.0, kind: sample.1, outcome: sample.2, wait: sample.3))
                }
                library.saveForLater("Pay the electricity bill")
                library.saveForLater("Book tickets")
                for word in [Word("Kubernetes"), Word("standup", shortFor: "Slack"), Word("Aarohi Deshmukh")] { library.add(word!) }
            }
            let trigger = TalkTrigger()
            let model = AppModel(library: library, setup: ShortcutSetup(trigger: trigger, for: .command), dictation: ShortcutSetup(trigger: trigger, for: .dictation), pill: PillModel(), hasKey: !isEmpty, micStatus: isEmpty ? .notDetermined : .authorized)
            if !isEmpty {
                model.tasks = tasks
            }
            model.hasElevenLabsKey = !isEmpty
            model.macOSUsesFn = isEmpty
            // One window for every page, as in the app, so anything that moves between pages shows up here.
            let window = MainWindow.make(model)
            window.appearance = NSAppearance(named: name == "light" ? .aqua : .darkAqua)
            window.setFrameOrigin(.init(x: -5000, y: -5000))
            window.orderFrontRegardless()
            for page in AppModel.Page.allCases + [.home] {
                model.page = page
                RunLoop.main.run(until: .now + 0.7)
                guard let view = window.contentView?.superview, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                let columns = scrollViews(in: view).map { $0.convert($0.bounds, to: nil) }
                print(name, page.rawValue, "window", window.frame.size, "bar", window.frame.height - window.contentLayoutRect.height, "columns", columns)
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "page-\(name)-\(page.rawValue).png"))
            }
            if !isEmpty {
                for (index, title) in [(1, "waiting"), (3, "done"), (4, "failed")] {
                    model.show(task: model.tasks[index].id)
                    shoot(window, to: folder.appending(path: "page-\(name)-task-\(title).png"))
                }
            }
            // Change the theme with the window open, as in Settings, so a view that misses the change shows up here.
            if name != "empty" {
                for theme in Theme.allCases {
                    Look.shared.theme = theme
                    for page in [AppModel.Page.home, .settings] {
                        model.page = page
                        RunLoop.main.run(until: .now + 0.4)
                        guard let view = window.contentView?.superview, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                        view.cacheDisplay(in: view.bounds, to: rep)
                        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "theme-\(theme.rawValue)-\(name)-\(page.rawValue).png"))
                    }
                }
            }
            window.orderOut(nil)
        }
    }

    private static func shoot(_ window: NSWindow, to file: URL) {
        RunLoop.main.run(until: .now + 0.7)
        guard let view = window.contentView?.superview, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
    }

    private static func scrollViews(in view: NSView) -> [NSScrollView] {
        view.subviews.flatMap { ($0 as? NSScrollView).map { [$0] } ?? scrollViews(in: $0) }
    }
}
#endif
