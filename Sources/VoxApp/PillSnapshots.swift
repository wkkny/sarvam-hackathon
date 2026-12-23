#if DEBUG
import SwiftUI
import VoxCore

/// Draws every pill state to PNG files: `VoxApp -renderPill <folder>`.
enum PillSnapshots {
    static func write(to folder: URL) {
        let choices = ["Google Chrome", "Google Drive", "Google Docs"].map { Choice(title: $0, detail: "App") {} }
        func app(_ name: String) -> ResultLine { .opened(.init(name: name, url: URL(filePath: "/System/Applications/\(name).app"))) }
        let states: [(String, PillState)] = [
            ("1-listening", .listening(isReady: true)), ("2-live", .live("YouTube pe Arijit ke gaane laga do")),
            ("3-long", .live("Mujhe kal shaam wali meeting ke notes chahiye aur uske baad wala budget sheet bhi kholo please, jo maine Priya ke saath banaya tha")),
            ("4-result", .result(.site, "Searched YouTube", .milliseconds(312))),
            ("5-answer", .answer("रिकर्शन एक ऐसी तकनीक है जिसमें कोई फंक्शन खुद को ही कॉल करता है, जब तक कोई बेस केस न आ जाए।", to: "Recursion kya hota hai?")),
            ("6-choices", .choices("Which app?", choices)), ("7-offer", .offer("No app called Instagram", Choice(title: "Search the web") {})),
            ("8-failure", .failure("Didn't catch that")), ("9-app", .result(.app, "Opened Slack", .milliseconds(148))),
            ("12-several", .summary([app("Notes"), app("Calculator")], .milliseconds(212))),
            ("13-with-answer", .summary([app("Calculator"), .init(kind: .answer, text: "Recursion ek technique hai jismein function khud ko call karta hai.")], .milliseconds(301))),
            ("14-mixed", .summary([app("Notes"), .searched(.youtube, "Arijit Singh"), .init(kind: .later, text: "Saved for later", label: "Book the train tickets for Diwali before the prices go up"), .init(kind: .web, text: "Searched the web", label: "weather"), app("Mail")], .milliseconds(240))),
            ("15-one-failed", .summary([app("Notes"), .init(kind: .app, text: L("No app called %@", "Instagram"), isFailure: true)], .milliseconds(198))),
            ("16-two-answers", .summary([.init(kind: .answer, text: "2 + 2 is 4."), .init(kind: .answer, text: "The capital of Assam is Dispur.")], .milliseconds(260))),
            ("10-later", .result(.later, "Saved for later", .milliseconds(274))), ("11-web", .result(.web, "Searched the web", .milliseconds(291))),
            ("30-dictating", .listening(isReady: true)), ("31-dictating-live", .live("Kal ki meeting shaam 5 baje kar dete hain, theek hai?")),
            ("32-dictating-long", .live("Hi Priya, kal shaam wali meeting ke notes bhej raha hoon, uske baad budget sheet bhi dekh lena please, jo humne saath mein banaya tha")),
            ("33-pasted", .result(.dictation, L("Pasted"), .milliseconds(184))), ("34-copied", .result(.dictation, L("Copied"), .milliseconds(171))),
            ("35-copied-permission", .notice(.dictation, L("Copied"), help: L("To paste, allow Vox under Accessibility in System Settings."))),
        ]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        writeAgents(to: folder)
        for (name, state) in states {
            let model = PillModel()
            model.level = -22
            model.isDictating = name.contains("dictating")
            model.state = state
            let renderer = ImageRenderer(content: PillView(model: model).frame(width: 520, height: 230).background(Color(white: 0.85)))
            renderer.scale = 2
            guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: folder.appending(path: "\(name).png"))
        }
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
            // A window, because scrolling text is not drawn by ImageRenderer.
            let view = NSHostingView(rootView: PillView(model: model).background(Color(white: 0.85)))
            let window = NSWindow(contentRect: .init(x: -5000, y: -5000, width: 520, height: 500), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            window.orderFrontRegardless()
            RunLoop.main.run(until: .now + 0.5)
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(name).png"))
            window.orderOut(nil)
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

    private static func scrollViews(in view: NSView) -> [NSScrollView] {
        view.subviews.flatMap { ($0 as? NSScrollView).map { [$0] } ?? scrollViews(in: $0) }
    }
}
#endif
