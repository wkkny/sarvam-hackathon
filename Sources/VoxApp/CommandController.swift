import AppKit
import AVFoundation
import KeyboardShortcuts
import VoxCore

/// Runs one voice command at a time: record, transcribe, route, act.
final class CommandController {
    private let pill: PillPanel
    private let model: AppModel
    private let recorder = Recorder()
    private let speaker = Speaker()
    private var speech: Task<Void, Never>?
    private let openSettings: () -> Void
    private let trigger: TalkTrigger
    private var client: SarvamClient?
    private var apps = AppIndex(apps: [])
    private var appScan: Task<Void, Never>?

    /// The current command. Starting or cancelling one replaces it, so late results are ignored.
    private var command: Task<Void, Never>?
    private var holdWatch: Task<Void, Never>?
    private var isRecording = false
    /// The user said the command, so an answer may be spoken too.
    private var isSpoken = false
    private var router: GuessingRouter?
    private var liveText = ""
    private var timing = Timing()

    init(trigger: TalkTrigger, pill: PillPanel, model: AppModel, openSettings: @escaping () -> Void) {
        self.trigger = trigger
        self.pill = pill
        self.model = model
        self.openSettings = openSettings
    }

    func start() {
        reloadKey()
        recorder.prepare()
        speaker.prepare()
        model.onKeyChange = { [weak self] in self?.reloadKey() }
        model.askForMicrophone = { [weak self] in self?.askForMicrophone() }
        model.run = { [weak self] in self?.run(typed: $0) }
        pill.onShown = { [weak self] in
            guard let self else { return }
            CancelShortcut.setEnabled($0, whileHolding: trigger.shortcut)
        }
        CancelShortcut.setEnabled(false, whileHolding: trigger.shortcut)
        pill.model.onDismiss = { [weak self] in self?.cancel() }
        trigger.onDown = { [weak self] in self?.keyDown() }
        trigger.onUp = { [weak self] in self?.keyUp() }
        trigger.onInterrupted = { [weak self] in if self?.isRecording == true { self?.cancel() } }
        KeyboardShortcuts.onKeyDown(for: .cancel) { [weak self] in self?.cancel() }
        KeyboardShortcuts.onKeyDown(for: .cancelWhileHeld) { [weak self] in self?.cancel() }
        appScan = Task { apps = await Task.detached { AppIndex.scan() }.value }
    }

    func reloadKey() { client = KeyStore.load().map(SarvamClient.init) }

    // MARK: Shortcut

    private func keyDown() {
        guard !isRecording, !model.setup.handleTestPress() else { return }
        command?.cancel()
        // First, so the microphone does not hear Vox.
        stopSpeaking()
        guard let client else {
            pill.show(.failure(L("Add your Sarvam API key first")))
            openSettings()
            return
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return askForMicrophone() }

        timing = Timing()
        isRecording = true
        isSpoken = true
        pill.show(.listening(isReady: false))
        watchHold()

        let audio = recorder.start(
            onLevel: { [weak self] level in Task { @MainActor in self?.heard(level) } },
            onFailure: { [weak self] in Task { @MainActor in self?.fail(VoxError.failed(L("The microphone didn't start"))) } }
        )
        let words = WordBook(model.library.words)
        let router = GuessingRouter(router: Router(client: client, answersIn: .saved), words: words)
        self.router = router
        liveText = ""
        let transcriber = Transcriber(client: client, keyterms: Keyterms.list(for: apps, words: model.library.words))
        Task { await client.warmUp() }
        command = Task { [weak self] in
            do {
                let transcript = try await transcriber.transcribe(audio) { text in
                    Task { @MainActor in self?.partial(words.correct(text), from: router) }
                }
                try await self?.run(words.correct(transcript), with: router)
            } catch {
                // A cancelled command was replaced or dismissed, so it has nothing to report.
                guard !Task.isCancelled else { return }
                self?.fail(VoxError(error))
            }
        }
    }

    private func keyUp() {
        guard isRecording else { return }
        guard timing.sinceStart > .milliseconds(250) else {
            cancel()
            pill.show(.hint(L("Hold to talk")))
            return
        }
        isRecording = false
        holdWatch?.cancel()
        timing.mark(.keyUp)
        recorder.stop()
        pill.model.isWorking = true
        if let router, !liveText.isEmpty { Task { [liveText] in await router.prepare(liveText) } }
    }

    private func askForMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                model.micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
                recorder.prepare()
                pill.show(granted ? .hint(L("Ready. Hold %@ and speak", trigger.shortcut.description)) : .failure(L("Vox needs the microphone")))
            }
        } else {
            pill.show(.failure(L("Allow the microphone in System Settings")))
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
        }
    }

    /// Runs a command typed in the window, or repeated from history.
    private func run(typed text: String) {
        guard let client, !isRecording else { return }
        command?.cancel()
        stopSpeaking()
        isSpoken = false
        timing = Timing()
        let words = WordBook(model.library.words)
        let router = GuessingRouter(router: Router(client: client, answersIn: .saved), words: words)
        self.router = router
        pill.show(.live(words.correct(text)))
        pill.model.isWorking = true
        command = Task { [weak self] in
            do {
                try await self?.run(words.correct(text), with: router)
            } catch {
                guard !Task.isCancelled else { return }
                self?.fail(VoxError(error))
            }
        }
    }

    /// Ends the recording if a modifier is released first, or after 30 seconds.
    private func watchHold() {
        holdWatch?.cancel()
        holdWatch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled, let self, isRecording else { return }
                let held = timing.sinceStart
                pill.model.secondsLeft = held > .seconds(25) ? max(0, 30 - Int(held / .seconds(1))) : nil
                if !trigger.modifiersHeld || held > .seconds(30) {
                    keyUp()
                    return
                }
            }
        }
    }

    private func cancel() {
        command?.cancel()
        stopSpeaking()
        if let router { Task { await router.cancel() } }
        router = nil
        endRecording()
        pill.hide()
    }

    private func endRecording() {
        holdWatch?.cancel()
        if isRecording { recorder.stop() }
        isRecording = false
    }

    private func fail(_ error: VoxError) {
        command?.cancel()
        endRecording()
        pill.show(.failure(L(error.message)))
        if error == .badKey { openSettings() }
    }

    // MARK: Progress

    private func heard(_ level: Double) {
        guard isRecording else { return }
        timing.mark(.firstAudio)
        pill.model.level = level
        if case .listening(isReady: false) = pill.model.state { pill.show(.listening(isReady: true)) }
    }

    private func partial(_ text: String, from source: GuessingRouter) {
        guard source === router, !text.isEmpty else { return }
        liveText = text
        // The last live text often arrives just after key up, and is the best one to guess from.
        guard isRecording else {
            Task { await source.prepare(text) }
            return
        }
        timing.mark(.firstPartial)
        pill.show(.live(text))
    }

    // MARK: Actions

    private func run(_ transcript: String, with router: GuessingRouter) async throws {
        try Task.checkCancellation()
        // The recording may still be open if Sarvam answered early.
        timing.mark(.transcript)
        pill.show(.live(transcript))
        let action: Action
        do {
            let result = try await router.route(transcript)
            action = result.action
            timing.guessed = result.guessed
        } catch {
            try Task.checkCancellation()
            let error = VoxError(error)
            guard [.invalidReply, .server(0)].contains(error) else { throw error }
            record(transcript, .unknown, L("Not sure what to do"))
            offerSearch(L("Not sure what to do with that"), for: transcript)
            return
        }
        try Task.checkCancellation()
        timing.mark(.route)
        try await perform(action, transcript: transcript)
    }

    private func perform(_ action: Action, transcript: String) async throws {
        switch action {
        case .webSearch(let query):
            open(SearchURL.web(query), title: L("Searched the web"), kind: .web, transcript)
        case .siteSearch(let site, let query):
            open(SearchURL.site(site, query), title: L("Searched %@", site.name), kind: .site, transcript)
        case .openApp(let name):
            let matches = apps.matches(name)
            switch matches.count {
            case 0:
                record(transcript, .unknown, L("No app called %@", name))
                offerSearch(L("No app called %@", name), for: transcript)
            case 1: launch(matches[0], transcript, timed: true)
            default:
                pill.show(.choices(L("Which app?"), matches.map { app in
                    Choice(title: app.name, icon: NSWorkspace.shared.icon(forFile: app.url.path)) { [weak self] in
                        self?.launch(app, transcript, timed: false)
                    }
                }))
            }
        case .answer(let text, let language):
            timing.mark(.action)
            record(transcript, .answer, text)
            pill.show(.answer(text, to: transcript))
            if isSpoken, UserDefaults.standard.object(forKey: Speaker.key) as? Bool ?? true, let client, let voice = Voice(for: text, language: language) {
                speak(client.speech(text, voice: voice))
            } else {
                timing.save()
            }
        case .findFile: pill.show(.hint(L("Opening files is coming next")))
        case .startFocus: pill.show(.hint(L("Focus sessions are coming soon")))
        case .rememberWord(let word):
            let elapsed = timing.mark(.action)
            model.library.add(word)
            record(transcript, .word, L("Remembered %@", word.text))
            finish(.result(.word, L("Remembered %@", word.text), elapsed))
        case .saveForLater(let item):
            let elapsed = timing.mark(.action)
            model.library.saveForLater(item)
            record(transcript, .later, L("Saved for later"))
            finish(.result(.later, L("Saved for later"), elapsed))
        }
    }

    /// The text is already on screen, so if speech fails there is nothing more to say.
    private func speak(_ sound: AsyncThrowingStream<Data, any Error>) {
        stopSpeaking()
        let timing = timing
        pill.model.isSpeaking = true
        speech = Task { [speaker, weak self] in
            do {
                try await speaker.play(sound) {
                    var timing = timing
                    timing.mark(.speech)
                    timing.save()
                }
            } catch { NSLog("Vox: speech failed: \(VoxError(error).message)") }
            guard !Task.isCancelled else { return }
            self?.pill.model.isSpeaking = false
        }
    }

    private func stopSpeaking() {
        speech?.cancel()
        speech = nil
        pill.model.isSpeaking = false
    }

    private func open(_ url: URL, title: String, kind: HistoryItem.Kind, _ transcript: String) {
        guard NSWorkspace.shared.open(url) else { return pill.show(.failure(L("Couldn't open the browser"))) }
        let elapsed = timing.mark(.action)
        record(transcript, kind, title)
        finish(.result(kind, title, elapsed))
    }

    private func launch(_ app: InstalledApp, _ transcript: String, timed: Bool) {
        let elapsed = timed ? timing.mark(.action) : nil
        NSWorkspace.shared.openApplication(at: app.url, configuration: .init()) { [weak self] _, error in
            guard error != nil else { return }
            Task { @MainActor in self?.pill.show(.failure(L("Couldn't open %@", app.name))) }
        }
        record(transcript, .app, L("Opened %@", app.name), isTimed: timed)
        finish(.result(.app, L("Opened %@", app.name), elapsed))
    }

    private func record(_ command: String, _ kind: HistoryItem.Kind, _ outcome: String, isTimed: Bool = true) {
        let wait = isTimed && kind != .unknown ? timing.mark(.action).map { Int($0 / .milliseconds(1)) } : nil
        model.library.record(.init(command: command, kind: kind, outcome: outcome, wait: wait))
    }

    private func offerSearch(_ message: String, for transcript: String) {
        pill.show(.offer(message, Choice(title: L("Search the web")) { [weak self] in
            NSWorkspace.shared.open(SearchURL.web(transcript))
            self?.pill.hide()
        }))
    }

    private func finish(_ state: PillState) {
        timing.mark(.action)
        pill.show(state)
        timing.save()
    }

    // MARK: Commands from the `vox` command line

    /// Runs apart from the user's own commands, so an agent never interrupts one.
    func answer(_ request: CLIRequest) async -> CLIReply {
        switch request.command {
        case .status: return .init(status: status)
        case .run:
            let text = request.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !text.isEmpty, text.count <= CLIRequest.maxCommandLength else {
                return .failure(.usage, "Give a command of up to \(CLIRequest.maxCommandLength) characters")
            }
            guard let client else { return .failure(.setup, "Add your Sarvam API key in Vox's Settings") }
            let words = WordBook(model.library.words)
            let command = words.correct(text)
            do {
                let router = GuessingRouter(router: Router(client: client, answersIn: .saved), words: words)
                return await perform(try await router.route(command).action, forAgent: command)
            } catch {
                return .failure(VoxError(error))
            }
        }
    }

    private var status: CLIReply.Status {
        let microphone: CLIReply.Status.Microphone = switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .blocked
        }
        return .init(
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev",
            hasKey: client != nil,
            microphone: microphone,
            activity: isRecording ? .listening : pill.model.state.kind == "voice" ? .working : .idle,
            shortcut: trigger.shortcut.description
        )
    }

    /// Like `perform`, but reports back instead of asking: an agent must never take the user's keyboard.
    private func perform(_ action: Action, forAgent command: String) async -> CLIReply {
        /// Shows and records it in the user's language, and reports it in English.
        func done(_ kind: HistoryItem.Kind, _ english: String, _ value: String..., url: URL? = nil) -> CLIReply {
            let title = Localizer.shared.text(english, value)
            model.library.record(.init(command: command, kind: kind, outcome: title))
            if pill.model.state.canBeReplaced { pill.show(.result(kind, title, nil)) }
            return .init(message: Localizer.fill(english, value), action: kind.rawValue, url: url?.absoluteString)
        }
        func open(_ url: URL, _ kind: HistoryItem.Kind, _ english: String, _ value: String...) -> CLIReply {
            guard NSWorkspace.shared.open(url) else { return .failure(.failed, "Couldn't open the browser") }
            return value.first.map { done(kind, english, $0, url: url) } ?? done(kind, english, url: url)
        }
        switch action {
        case .webSearch(let query): return open(SearchURL.web(query), .web, "Searched the web")
        case .siteSearch(let site, let query): return open(SearchURL.site(site, query), .site, "Searched %@", site.name)
        case .openApp(let name):
            await appScan?.value
            let matches = apps.matches(name)
            guard let app = matches.first else { return .failure(.notFound, "No app called \(name)") }
            guard matches.count == 1 else { return .failure(.severalMatches, "Several apps match. Use the full name of one", matches: matches.map(\.name)) }
            do {
                _ = try await NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
                return done(.app, "Opened %@", app.name)
            } catch {
                return .failure(.failed, "Couldn't open \(app.name)")
            }
        case .answer(let text, let language):
            // The agent asked, so the answer goes to the agent and not onto the user's screen.
            model.library.record(.init(command: command, kind: .answer, outcome: text))
            return .init(message: text, action: HistoryItem.Kind.answer.rawValue, language: language)
        case .rememberWord(let word):
            model.library.add(word)
            return done(.word, "Remembered %@", word.text)
        case .saveForLater(let item):
            model.library.saveForLater(item)
            return done(.later, "Saved for later")
        case .findFile: return .failure(.notAvailable, "Vox can't open files yet")
        case .startFocus: return .failure(.notAvailable, "Vox can't start focus sessions yet")
        }
    }
}
