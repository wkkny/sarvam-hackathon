import AppKit
import AVFoundation
import KeyboardShortcuts
import VoxCore

/// Runs one voice command at a time: record, transcribe, route, act. A dictation is typed instead of routed.
final class CommandController {
    private let pill: PillPanel
    private let model: AppModel
    private let recorder = Recorder()
    private let speaker = Speaker()
    private var speech: Task<Void, Never>?
    private var onSpoken: ((Bool) -> Void)?
    private let inbox: AgentInbox
    var openMessage: (HistoryItem) -> Void = { _ in }
    private let openSettings: () -> Void
    private let trigger: TalkTrigger
    private var client: SarvamClient? { clients?.sarvam }
    private var clients: SpeechClients?
    private var apps = AppIndex(apps: [])
    private var appScan: Task<Void, Never>?

    /// The current command. Starting or cancelling one replaces it, so late results are ignored.
    private var command: Task<Void, Never>?
    private var holdWatch: Task<Void, Never>?
    private var isRecording = false
    /// Which shortcut started the latest recording.
    private var purpose = HoldPurpose.command
    /// The user said the command, so an answer may be spoken too.
    private var isSpoken = false
    /// The recording in progress. Live text from an older one is ignored.
    private var recordingID = UUID()
    private var router: GuessingRouter?
    private var liveText = ""
    private var timing = Timing()

    init(trigger: TalkTrigger, pill: PillPanel, model: AppModel, openSettings: @escaping () -> Void) {
        self.trigger = trigger
        self.pill = pill
        inbox = AgentInbox(pill: pill)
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
        pill.onHidden = { [weak self] in
            // Whatever covered an agent's message has gone. Let the pill finish shrinking first.
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                self?.inbox.showNext()
            }
        }
        pill.onTakesEscape = { [weak self] in
            guard let self else { return }
            CancelShortcut.setEnabled($0, whileHolding: trigger.shortcut(for: purpose))
        }
        CancelShortcut.setEnabled(false, whileHolding: nil)
        pill.model.onDismiss = { [weak self] in self?.cancel() }
        trigger.onDown = { [weak self] in self?.keyDown($0) }
        // The other shortcut does nothing during a recording, so letting go of it must not end the recording.
        trigger.onUp = { [weak self] in if self?.purpose == $0 { self?.keyUp() } }
        trigger.onInterrupted = { [weak self] in if self?.isRecording == true, self?.purpose == $0 { self?.cancel() } }
        KeyboardShortcuts.onKeyDown(for: .cancel) { [weak self] in self?.cancel() }
        KeyboardShortcuts.onKeyDown(for: .cancelWhileHeld) { [weak self] in self?.cancel() }
        startInbox()
        appScan = Task { apps = await Task.detached { AppIndex.scan() }.value }
    }

    func reloadKey() { clients = KeyStore.sarvam.load().map { SpeechClients(SarvamClient(key: $0)) } }

    // MARK: Shortcut

    private func keyDown(_ purpose: HoldPurpose) {
        guard !isRecording, !(purpose == .command ? model.setup : model.dictation).handleTestPress() else { return }
        // A dictation that has been spoken is still typed, even if the user has already started the next thing.
        let earlier = self.purpose == .dictation ? command : nil
        if earlier == nil { command?.cancel() }
        // Only the talk shortcut answers an agent. A question that dictation covers comes back afterwards.
        let question = purpose == .command ? inbox.questionToAnswer : nil
        // First, so the microphone does not hear Vox.
        stopSpeaking()
        guard let client, let clients else {
            pill.show(.failure(L("Add your Sarvam API key first")))
            openSettings()
            return
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return askForMicrophone() }

        timing = Timing()
        isRecording = true
        isSpoken = true
        self.purpose = purpose
        pill.model.isDictating = purpose == .dictation
        pill.model.replyingTo = question
        pill.show(.listening(isReady: false))
        // The pill may already have been up for the other shortcut, whose keys go with Esc.
        CancelShortcut.setEnabled(true, whileHolding: trigger.shortcut(for: purpose))
        watchHold()

        let audio = recorder.start(
            onLevel: { [weak self] level in Task { @MainActor in self?.heard(level) } },
            onFailure: { [weak self] in Task { @MainActor in self?.fail(VoxError.failed(L("The microphone didn't start"))) } }
        )
        let words = WordBook(model.library.words)
        // A reply goes back to the agent as it is, and a dictation is typed as it is, so there is nothing to route.
        let router = question == nil && purpose == .command ? GuessingRouter(router: Router(client: client, answersIn: .saved), words: words) : nil
        self.router = router
        let id = UUID()
        recordingID = id
        liveText = ""
        let transcriber = Transcriber(service: clients.listener, keyterms: Keyterms.list(for: apps, words: model.library.words))
        Task { await clients.warmUp() }
        if purpose == .command, question == nil { Task { await BackupAgent.shared.helper()?.warmUp() } }
        command = Task { [weak self] in
            do {
                let transcript = try await transcriber.transcribe(audio) { text in
                    Task { @MainActor in self?.partial(words.correct(text), from: id) }
                }
                await earlier?.value
                if purpose == .dictation {
                    try Task.checkCancellation()
                    await self?.type(words.correct(transcript), from: id)
                } else if let question {
                    try Task.checkCancellation()
                    self?.reply(words.correct(transcript), to: question)
                } else if let router {
                    try await self?.run(words.correct(transcript), with: router)
                }
            } catch {
                // A cancelled command was replaced or dismissed, so it has nothing to report.
                guard !Task.isCancelled, self?.recordingID == id else { return }
                self?.fail(VoxError(error))
            }
        }
    }

    private func keyUp() {
        guard isRecording else { return }
        guard timing.sinceStart > .milliseconds(250) else {
            let isReply = pill.model.replyingTo != nil
            cancel()
            if !isReply { pill.show(.hint(L("Hold to talk"))) }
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
                pill.show(granted ? .hint(L("Ready. Hold %@ and speak", model.setup.shortcut.description)) : .failure(L("Vox needs the microphone")))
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
        pill.model.isDictating = false
        pill.model.replyingTo = nil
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
                if !trigger.modifiersHeld(for: purpose) || held > .seconds(30) {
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
        if pill.model.replyingTo != nil {
            // Stops only the reply. The question comes back, and closing it again dismisses it.
            pill.model.replyingTo = nil
            pill.hide()
        } else if case .agent(let message) = pill.model.state {
            pill.hide()
            inbox.dismiss(message)
        } else {
            pill.hide()
        }
    }

    /// Puts dictated words where the user is typing.
    private func type(_ text: String, from recording: UUID) async {
        if recording == recordingID {
            timing.mark(.transcript)
            pill.show(.live(text))
        }
        // In its own task, so Esc cannot stop it before it gives the clipboard back.
        let outcome = await Task { await TextInserter.insert(text) }.value
        let title = outcome == .pasted ? L("Pasted") : L("Copied")
        // If not, the pill and the timing now belong to something else. The text still arrived.
        let isCurrent = !Task.isCancelled && recording == recordingID
        record(text, .dictation, title, isTimed: isCurrent)
        guard isCurrent else { return }
        let elapsed = timing.mark(.action)
        finish(outcome == .copiedNeedsPermission
            ? .notice(.dictation, title, help: L("To paste, allow Vox under Accessibility in System Settings."))
            : .result(.dictation, title, elapsed))
    }

    /// Never run as a command, even if the agent has stopped waiting.
    private func reply(_ text: String, to question: AgentMessage) {
        endRecording()
        pill.model.replyingTo = nil
        let sender = question.sender == AgentMessage.unknownSender ? L("An agent") : question.sender
        pill.show(inbox.answer(question, text) ? .result(.agent, L("Sent to %@", sender), nil) : .hint(L("%@ stopped waiting", sender)))
    }

    private func endRecording() {
        holdWatch?.cancel()
        if isRecording { recorder.stop() }
        isRecording = false
    }

    private func fail(_ error: VoxError) {
        command?.cancel()
        endRecording()
        pill.model.replyingTo = nil
        pill.show(.failure(L(error.message)))
        if error.isKeyProblem { openSettings() }
    }

    // MARK: Progress

    private func heard(_ level: Double) {
        guard isRecording else { return }
        timing.mark(.firstAudio)
        pill.model.level = level
        if case .listening(isReady: false) = pill.model.state { pill.show(.listening(isReady: true)) }
    }

    private func partial(_ text: String, from recording: UUID) {
        guard recording == recordingID, !text.isEmpty else { return }
        liveText = text
        // The last live text often arrives just after key up, and is the best one to guess from.
        guard isRecording else {
            if let router { Task { await router.prepare(text) } }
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
        let plan: Plan
        do {
            let result = try await route(transcript, with: router)
            plan = result.plan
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
        if let action = plan.actions.first, plan.actions.count == 1, plan.missed == 0 {
            try await perform(action, transcript: transcript)
        } else {
            try await perform(plan.actions, missed: plan.missed, transcript: transcript)
        }
    }

    /// Sarvam works out the command. If it can't, or leaves part out, the backup model tries.
    private func route(_ command: String, with router: GuessingRouter) async throws -> (plan: Plan, guessed: Bool) {
        do {
            let result = try await router.route(command)
            guard result.plan.missed > 0, result.plan.actions.count < Plan.limit,
                  let plan = try? await BackupAgent.shared.helper()?.route(command, answersIn: .saved), plan.missed == 0 else { return result }
            return (plan, false)
        } catch {
            guard !Task.isCancelled, [.invalidReply, .server(0)].contains(VoxError(error)),
                  let plan = try? await BackupAgent.shared.helper()?.route(command, answersIn: .saved) else { throw error }
            return (plan, false)
        }
    }

    /// Runs several actions in the order they were said, then reports on all of them together.
    private func perform(_ actions: [Action], missed: Int, transcript: String) async throws {
        // An app the user still has to pick holds its place with nil.
        var lines: [ResultLine?] = [], opened: [String] = [], unclear: [(line: Int, matches: [InstalledApp])] = [], answers: [(text: String, language: String?)] = []
        var fileChoices: [(Int, [FileMatch])] = []
        for action in actions {
            try Task.checkCancellation()
            switch action {
            case .openApp(let name):
                let matches = apps.matches(name)
                switch matches.count {
                case 0: lines.append(.init(kind: .app, text: L("No app called %@", name), isFailure: true))
                case 1:
                    open(matches[0])
                    opened.append(matches[0].name)
                    lines.append(.opened(matches[0]))
                default:
                    unclear.append((lines.count, matches))
                    lines.append(nil)
                }
            case .findFile(let query, let type, let modified):
                let search = FileSearch(query, type: type, modified: modified)
                let result = await search.run(for: transcript, backup: await BackupAgent.shared.helper())
                try Task.checkCancellation()
                if result.files.isEmpty {
                    let message = result.denied ? L("Allow folder access") : !result.finished ? L("Search incomplete") : L("No matching file: %@", search.terms)
                    lines.append(.init(kind: .file, text: message, isFailure: true))
                } else if result.finished && result.files.count == 1 {
                    lines.append(try await openFile(result.files[0]).line)
                } else {
                    fileChoices.append((lines.count, result.files))
                    lines.append(nil)
                }
            case .answer(let text, let language): answers.append((text, language))
            case .playOnSpotify(let query): lines.append(Self.line(for: try await Spotify.play(query), query))
            case .media(let command, let player): lines.append(Self.line(for: await MediaControl.run(command, on: player), command, player))
            default: lines.append(carryOut(action))
            }
        }
        let elapsed = timing.mark(.action)
        if missed > 0 { lines.append(.init(kind: .unknown, text: L("Some of that was left out"), isFailure: true)) }

        func finish() {
            let all = lines.compactMap(\.self) + answers.map { .init(kind: .answer, text: $0.text) }
            // History names all the apps in one phrase.
            var outcome = all.filter { $0.kind != .app || $0.isFailure }.map(\.text)
            if !opened.isEmpty { outcome.insert(L("Opened %@", Localizer.shared.list(opened)), at: 0) }
            record(transcript, all.first { !$0.isFailure }?.kind ?? .unknown, outcome.joined(separator: " · "))
            if all.count == 1, let line = all.first, line.kind == .file {
                pill.show(line.isFailure ? .failure(line.text) : .result(.file, line.text, elapsed))
            } else {
                pill.show(.summary(all, elapsed))
            }
            let speech = answers.map(\.text).joined(separator: " ")
            if !speakAnswer(speech, language: answers.first?.language) { timing.save() }
        }
        /// Everything clear is done. Ask about the rest one at a time.
        func askNext() {
            if !fileChoices.isEmpty {
                let (line, files) = fileChoices.removeFirst()
                pill.show(.choices(L("Which file?"), files.map { file in
                    let folder = FileMatch.display(file.url.deletingLastPathComponent().lastPathComponent)
                    let detail = folder + " · " + file.modified.formatted(date: .abbreviated, time: .shortened)
                    return Choice(title: file.name, detail: detail, icon: NSWorkspace.shared.icon(forFile: file.path)) { [weak self] in
                        guard let self else { return }
                        self.pill.show(.live(transcript))
                        self.command = Task {
                            guard let result = try? await self.openFile(file) else { return }
                            lines[line] = result.line
                            askNext()
                        }
                    }
                }))
                return
            }
            guard !unclear.isEmpty else { return finish() }
            let (line, matches) = unclear.removeFirst()
            pill.show(.choices(L("Which app?"), matches.map { app in
                Choice(title: app.name, icon: NSWorkspace.shared.icon(forFile: app.url.path)) { [weak self] in
                    self?.open(app)
                    opened.append(app.name)
                    lines[line] = .opened(app)
                    askNext()
                }
            }))
        }
        askNext()
    }

    /// Any action except opening an app or answering, which can need more from the user or the pill.
    private func carryOut(_ action: Action) -> ResultLine {
        func search(_ url: URL, _ line: ResultLine) -> ResultLine {
            NSWorkspace.shared.open(url) ? line : .init(kind: line.kind, text: L("Couldn't open the browser"), isFailure: true)
        }
        switch action {
        case .webSearch(let query): return search(SearchURL.web(query), .init(kind: .web, text: L("Searched the web"), label: query))
        case .siteSearch(let site, let query): return search(SearchURL.site(site, query), .searched(site, query))
        case .rememberWord(let word):
            model.library.add(word)
            return .init(kind: .word, text: L("Remembered %@", word.text), label: word.text)
        case .saveForLater(let item):
            model.library.saveForLater(item)
            return .init(kind: .later, text: L("Saved for later"), label: item)
        case .startFocus: return .init(kind: .unknown, text: L("Focus sessions are coming soon"), isFailure: true)
        case .findFile, .openApp, .answer, .playOnSpotify, .media, .lookUp, .work, .controlTask, .askUser: return .init(kind: .unknown, text: "", isFailure: true)
        }
    }

    private static func line(for outcome: MediaOutcome, _ command: MediaCommand, _ player: MediaPlayer?) -> ResultLine {
        switch outcome {
        case .done: .init(kind: .media, text: command.title)
        case .nothingToControl where player == .youtube && command == .resume: .init(kind: .media, text: L("No YouTube video to resume"), isFailure: true)
        case .nothingToControl: .init(kind: .media, text: player.map { L("Nothing is playing on %@", $0.name) } ?? L("Couldn't control the player"), isFailure: true)
        case .failed where player != nil && !MediaControl.isAllowed: .init(kind: .media, text: L("Allow Accessibility for Vox to control %@", player!.name), isFailure: true)
        case .failed: .init(kind: .media, text: L("Couldn't control the player"), isFailure: true)
        }
    }

    private static func line(for outcome: Spotify.Outcome, _ query: String) -> ResultLine {
        switch outcome {
        case .playing(let song): .init(kind: .media, text: L("Playing %@", song), label: song)
        case .searched: .init(kind: .media, text: L("Press play in Spotify"), label: "\(query) · Spotify")
        case .needsPermission: .init(kind: .media, text: L("Allow Accessibility for Vox to play songs"), isFailure: true)
        case .notInstalled: .init(kind: .media, text: L("No app called %@", "Spotify"), isFailure: true)
        }
    }

    private func perform(_ action: Action, transcript: String) async throws {
        switch action {
        case .playOnSpotify(let query):
            let line = Self.line(for: try await Spotify.play(query), query)
            try Task.checkCancellation()
            guard !line.isFailure else { return pill.show(.failure(line.text)) }
            let elapsed = timing.mark(.action)
            record(transcript, .media, line.text)
            finish(.result(.media, line.text, elapsed))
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
            if !speakAnswer(text, language: language) { timing.save() }
        case .media(let command, let player):
            let line = Self.line(for: await MediaControl.run(command, on: player), command, player)
            try Task.checkCancellation()
            let elapsed = timing.mark(.action)
            guard !line.isFailure else { return pill.show(.failure(line.text)) }
            record(transcript, .media, line.text)
            finish(.result(.media, line.text, elapsed))
        case .findFile: try await perform([action], missed: 0, transcript: transcript)
        case .startFocus: pill.show(.hint(L("Focus sessions are coming soon")))
        // Connected once the task engine is in.
        case .lookUp, .work, .controlTask, .askUser: break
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

    /// False if the answer should only be read. Otherwise the timing is saved when the voice starts.
    private func speakAnswer(_ text: String, language: String?) -> Bool {
        guard isSpoken, !text.isEmpty, UserDefaults.standard.object(forKey: Speaker.key) as? Bool ?? true,
              let clients, let voice = Voice(for: text, language: language) else { return false }
        let timing = timing
        speak(clients.speech(text, voice: voice)) {
            var timing = timing
            timing.mark(.speech)
            timing.save()
        }
        return true
    }

    /// The text is already on screen, so if speech fails there is nothing more to say.
    /// `onEnd` says whether it played to the end, or could not play at all, rather than being cut off.
    private func speak(_ sound: AsyncThrowingStream<Data, any Error>, onStart: @escaping @MainActor @Sendable () -> Void = {}, onEnd: ((Bool) -> Void)? = nil) {
        stopSpeaking()
        onSpoken = onEnd
        pill.model.isSpeaking = true
        speech = Task { [speaker, weak self] in
            do {
                try await speaker.play(sound, onStart: onStart)
            } catch { NSLog("Vox: speech failed: \(VoxError(error).message)") }
            guard !Task.isCancelled else { return }
            self?.endSpeech(wasHeard: true)
        }
    }

    private func stopSpeaking() {
        speech?.cancel()
        speech = nil
        endSpeech(wasHeard: false)
    }

    private func endSpeech(wasHeard: Bool) {
        pill.model.isSpeaking = false
        let onSpoken = onSpoken
        self.onSpoken = nil
        onSpoken?(wasHeard)
    }

    // MARK: Messages from agents

    private func startInbox() {
        inbox.isBusy = { [weak self] in
            guard let self else { return true }
            return isRecording || pill.model.isSpeaking
        }
        inbox.stopSpeaking = { [weak self] in self?.stopSpeaking() }
        inbox.record = { [weak self] message, reply in
            self?.model.library.record(Self.item(message, outcome: reply ?? (message.isQuestion ? L("No reply") : message.sender)))
        }
        inbox.speak = { [weak self] message, done in
            guard let self, UserDefaults.standard.object(forKey: Speaker.agentKey) as? Bool ?? true, let clients,
                  let voice = Voice(for: message.spoken, language: message.language) else { return done(true) }
            speak(clients.speech(message.spoken, voice: voice), onEnd: done)
        }
        pill.model.onOpen = { [weak self] message in
            guard let self else { return }
            openMessage(Self.item(message, outcome: message.sender))
            // A question stays open in the pill, to be answered after reading.
            guard !message.isQuestion else { return pill.model.isExpanded = false }
            speech?.cancel()
            endSpeech(wasHeard: true)
            pill.hide()
        }
    }

    private static func item(_ message: AgentMessage, outcome: String) -> HistoryItem {
        .init(command: message.text, kind: .agent, outcome: outcome, sender: message.sender, details: message.details)
    }

    private func post(_ request: CLIRequest) async -> CLIReply {
        guard let text = request.text, text.count <= request.command.maxLength, (request.details?.utf8.count ?? 0) <= CLIRequest.maxDetailsBytes,
              let message = AgentMessage(request) else {
            return .failure(.usage, "Give up to \(request.command.maxLength) characters of text, and up to \(CLIRequest.maxDetailsBytes / 1000) KB of details")
        }
        if message.isQuestion {
            guard client != nil else { return .failure(.setup, "The user can't reply until they add a Sarvam API key in Vox's Settings") }
            guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return .failure(.setup, "The user can't reply until they allow Vox to use the microphone") }
        }
        pill.model.shortcut = model.setup.shortcut.description
        return await inbox.post(message, waits: message.isQuestion || request.wait == true, timeout: message.isQuestion ? min(3600, max(5, request.timeout ?? 120)) : nil)
    }

    private func openFile(_ file: FileMatch) async throws -> (line: ResultLine, english: String) {
        let target = await Task.detached(priority: .userInitiated) { file.destination() }.value
        try Task.checkCancellation()
        let name = FileMatch.display(target.url.lastPathComponent)
        if !target.open {
            NSWorkspace.shared.activateFileViewerSelecting([target.url])
            return (.init(kind: .file, text: L("Shown in Finder: %@", name)), "Shown in Finder: " + name)
        }
        guard NSWorkspace.shared.open(target.url) else {
            return (.init(kind: .file, text: L("Couldn't open %@", name), isFailure: true), "Couldn't open " + name)
        }
        return (.init(kind: .file, text: L("Opened %@", name)), "Opened " + name)
    }

    private func open(_ url: URL, title: String, kind: HistoryItem.Kind, _ transcript: String) {
        guard NSWorkspace.shared.open(url) else { return pill.show(.failure(L("Couldn't open the browser"))) }
        let elapsed = timing.mark(.action)
        record(transcript, kind, title)
        finish(.result(kind, title, elapsed))
    }

    private func launch(_ app: InstalledApp, _ transcript: String, timed: Bool) {
        let elapsed = timed ? timing.mark(.action) : nil
        open(app)
        record(transcript, .app, L("Opened %@", app.name), isTimed: timed)
        finish(.result(.app, L("Opened %@", app.name), elapsed))
    }

    private func open(_ app: InstalledApp) {
        NSWorkspace.shared.openApplication(at: app.url, configuration: .init()) { [weak self] _, error in
            guard error != nil else { return }
            Task { @MainActor in self?.pill.show(.failure(L("Couldn't open %@", app.name))) }
        }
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
        case .find:
            let text = request.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let limit = request.limit ?? 10
            guard !text.isEmpty, text.count <= CLIRequest.maxCommandLength, (1...50).contains(limit) else {
                return .failure(.usage, "Give a query of up to 500 characters and a limit from 1 to 50")
            }
            let result = await FileSearch(text).run(limit: limit)
            if result.files.isEmpty && result.denied { return .failure(.notAllowed, "Allow folder access") }
            if result.files.isEmpty && !result.finished { return .failure(.timeout, "Search incomplete") }
            var reply = CLIReply(action: "find")
            reply.files = result.files
            return reply
        case .say, .ask: return await post(request)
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
                return await perform(try await route(command, with: router).plan, forAgent: command)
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
            shortcut: model.setup.shortcut.description
        )
    }

    /// Like `perform`, but reports back instead of asking: an agent must never take the user's keyboard.
    private func perform(_ plan: Plan, forAgent command: String) async -> CLIReply {
        var parts: [CLIReply] = [], lines: [ResultLine] = []
        // Resolve choices before running any part of an agent's command.
        var files: [Int: FileMatch] = [:]
        for (index, action) in plan.actions.enumerated() {
            switch action {
            case .openApp(let name):
                await appScan?.value
                let matches = apps.matches(name)
                if matches.count > 1 {
                    return .failure(.severalMatches, "Several apps match. Use the full name of one", matches: matches.map(\.name))
                }
            case .findFile(let query, let type, let modified):
                let search = FileSearch(query, type: type, modified: modified)
                let result = await search.run(for: command, backup: await BackupAgent.shared.helper())
                guard let file = result.files.first else {
                    if result.denied { return .failure(.notAllowed, "Allow folder access") }
                    if !result.finished { return .failure(.timeout, "Search incomplete") }
                    return .failure(.notFound, "No matching file: " + FileMatch.display(search.terms))
                }
                guard result.finished, result.files.count == 1 else {
                    return .failure(.severalMatches, "Choose a file", matches: result.files.map(\.path))
                }
                files[index] = file
            default: break
            }
        }
        for (index, action) in plan.actions.enumerated() {
            let (reply, line) = await perform(action, file: files[index])
            parts.append(reply)
            if let line { lines.append(line) }
        }
        if plan.missed > 0 { parts.append(.failure(.notUnderstood, "Some of the command was not understood, or it asked for more than \(Plan.limit) things")) }

        if let first = lines.first {
            model.library.record(.init(command: command, kind: first.kind, outcome: lines.map(\.text).joined(separator: " · ")))
            // Answers go to the agent, not onto the user's screen.
            let shown = lines.filter { $0.kind != .answer }
            if !shown.isEmpty, pill.model.state.canBeReplaced { pill.show(shown.count == 1 ? .result(shown[0].kind, shown[0].text, nil) : .summary(shown, nil)) }
        }
        guard parts.count > 1 else { return parts[0] }
        var reply = CLIReply()
        reply.results = parts
        reply.error = parts.compactMap(\.error).first
        reply.ok = reply.error == nil
        return reply
    }

    /// The reply is in English for the agent. The line is in the user's language, for the pill and History.
    private func perform(_ action: Action, file: FileMatch?) async -> (CLIReply, ResultLine?) {
        func done(_ english: String, _ value: String..., line: ResultLine, url: URL? = nil) -> (CLIReply, ResultLine?) {
            (.init(message: Localizer.fill(english, value), action: line.kind.rawValue, url: url?.absoluteString), line)
        }
        func failed(_ code: CLIErrorCode, _ message: String, matches: [String]? = nil) -> (CLIReply, ResultLine?) { (.failure(code, message, matches: matches), nil) }
        switch action {
        case .webSearch(let query):
            let url = SearchURL.web(query), line = carryOut(action)
            return line.isFailure ? failed(.failed, "Couldn't open the browser") : done("Searched the web", line: line, url: url)
        case .siteSearch(let site, let query):
            let url = SearchURL.site(site, query), line = carryOut(action)
            return line.isFailure ? failed(.failed, "Couldn't open the browser") : done("Searched %@", site.name, line: line, url: url)
        case .playOnSpotify(let query):
            guard let outcome = try? await Spotify.play(query) else { return failed(.failed, "Couldn't play it in Spotify") }
            let line = Self.line(for: outcome, query)
            return switch outcome {
            case .playing(let song): done("Playing %@", song, line: line)
            case .searched: failed(.failed, "Opened the search in Spotify, but couldn't press play")
            case .needsPermission: failed(.setup, "Opened the search in Spotify. To play songs, the user must allow Vox under Accessibility in System Settings")
            case .notInstalled: failed(.notFound, "Spotify is not installed")
            }
        case .openApp(let name):
            await appScan?.value
            let matches = apps.matches(name)
            guard let app = matches.first else { return failed(.notFound, "No app called \(name)") }
            guard matches.count == 1 else { return failed(.severalMatches, "Several apps match. Use the full name of one", matches: matches.map(\.name)) }
            do {
                _ = try await NSWorkspace.shared.openApplication(at: app.url, configuration: .init())
                return done("Opened %@", app.name, line: .opened(app))
            } catch {
                return failed(.failed, "Couldn't open \(app.name)")
            }
        case .answer(let text, let language):
            return (.init(message: text, action: HistoryItem.Kind.answer.rawValue, language: language), .init(kind: .answer, text: text))
        case .rememberWord(let word): return done("Remembered %@", word.text, line: carryOut(action))
        case .saveForLater: return done("Saved for later", line: carryOut(action))
        case .media(let command, let player):
            let outcome = await MediaControl.run(command, on: player)
            return switch outcome {
            case .done: done(command.englishTitle, line: Self.line(for: outcome, command, player))
            case .nothingToControl: failed(.notFound, "Nothing to control\(player.map { " on \($0.name)" } ?? "")")
            case .failed where player != nil && !MediaControl.isAllowed: failed(.setup, "To control \(player!.name), the user must allow Vox under Accessibility in System Settings")
            case .failed: failed(.failed, "Couldn't control the player")
            }
        case .findFile:
            guard let file else { return failed(.notFound, "No matching file") }
            guard let outcome = try? await openFile(file) else { return failed(.dismissed, "Cancelled") }
            if outcome.line.isFailure { return failed(.failed, outcome.english) }
            return (.init(message: outcome.english, action: "file"), outcome.line)
        case .lookUp, .work, .controlTask, .askUser: return failed(.notAvailable, "Not available yet")
        case .startFocus: return failed(.notAvailable, "Vox can't start focus sessions yet")
        }
    }
}
