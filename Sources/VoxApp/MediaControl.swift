import AppKit
import ApplicationServices
import CoreAudio
import VoxCore

nonisolated enum MediaOutcome: Equatable, Sendable { case done, nothingToControl, failed }

/// Controls whatever is playing, or a player the user named.
///
/// macOS has no public way to do this without the Accessibility permission. `NowPlaying` is the private one. It can
/// only reach the player macOS says is current: asked for any other app, macOS sends the command to the current one
/// and still reports success. So a named player that is not current is controlled through its own buttons instead.
enum MediaControl {
    /// Needed only for a named player that is not the current one.
    static var isAllowed: Bool { AXIsProcessTrusted() }

    static func run(_ command: MediaCommand, on player: MediaPlayer?) async -> MediaOutcome {
        guard let player else { return NowPlaying.send(command) ? .done : .failed }
        let apps = player == .spotify ? NSRunningApplication.runningApplications(withBundleIdentifier: Spotify.bundleID) : browsers()
        guard !apps.isEmpty else { return .nothingToControl }
        if let current = await NowPlaying.currentApp(), apps.contains(where: { $0.processIdentifier == current }) {
            return NowPlaying.send(command) ? .done : .failed
        }
        guard isAllowed else { return .failed }
        for app in apps {
            let id = app.bundleIdentifier ?? "", pid = app.processIdentifier
            let outcome = player == .spotify ? await SpotifyMenu.run(command, pid: pid, id: id) : await YouTubePage.run(command, pid: pid, id: id)
            if outcome != .nothingToControl { return outcome }
        }
        return .nothingToControl
    }

    /// What is playing or paused, so an agent can tell what "stop" is about.
    static func playing() async -> DecisionState.Playing? {
        guard let pid = await NowPlaying.currentApp(), let app = NSRunningApplication(processIdentifier: pid), let name = app.localizedName else { return nil }
        return .init(player: name, isPaused: !AudioOutput.isPlaying(app.bundleIdentifier ?? ""))
    }

    /// Every open browser, starting with the default one.
    private static func browsers() -> [NSRunningApplication] {
        let page = SearchURL.site(.youtube, ""), workspace = NSWorkspace.shared
        let installed = [workspace.urlForApplication(toOpen: page)].compactMap(\.self) + workspace.urlsForApplications(toOpen: page)
        var seen: Set<String> = []
        return installed.compactMap { Bundle(url: $0)?.bundleIdentifier }.filter { seen.insert($0).inserted }
            .flatMap(NSRunningApplication.runningApplications(withBundleIdentifier:))
    }
}

/// The private MediaRemote framework. It is looked up when used, and Vox says so if a macOS update removes it.
private enum NowPlaying {
    private typealias Send = @convention(c) (UInt32, CFDictionary?) -> Bool
    private typealias GetPaths = @convention(c) (AnyObject?, DispatchQueue, @escaping @Sendable @convention(block) (NSArray?) -> Void) -> Void

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        guard let framework = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let symbol = dlsym(framework, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }
    private static let send = function("MRMediaRemoteSendCommand", as: Send.self)
    private static let getPaths = function("MRMediaRemoteGetActivePlayerPathsForOrigin", as: GetPaths.self)

    /// Goes to the current player, like the media keys. macOS does not say whether anything happened.
    static func send(_ command: MediaCommand) -> Bool {
        let code: UInt32 = switch command {
        case .resume: 0
        case .pause: 1
        case .next: 4
        case .previous: 5
        }
        return send?(code, nil) ?? false
    }

    /// The app that `send` would reach. Nil if there is none, or macOS doesn't say.
    static func currentApp() async -> pid_t? {
        guard let getPaths else { return nil }
        let (replies, reply) = AsyncStream.makeStream(of: pid_t?.self, bufferingPolicy: .bufferingOldest(1))
        getPaths(nil, .global(qos: .userInitiated)) { paths in
            reply.yield(paths?.firstObject.flatMap { pid(in: $0 as AnyObject) })
        }
        let timeout = Task {
            try await Task.sleep(for: .seconds(1))
            reply.finish()
        }
        defer { timeout.cancel() }
        for await pid in replies { return pid }
        return nil
    }

    private nonisolated static func pid(in path: AnyObject) -> pid_t? {
        guard let path = path as? NSObject, path.responds(to: Selector(("client"))),
              let client = path.perform(Selector(("client")))?.takeUnretainedValue() as? NSObject,
              client.responds(to: Selector(("processIdentifier"))) else { return nil }
        return client.value(forKey: "processIdentifier") as? pid_t
    }
}

/// Whether an app is making sound. Core Audio tells any app, without a permission.
nonisolated enum AudioOutput {
    static func isPlaying(_ bundleID: String) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return false }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return false }
        return processes.contains { process in
            var running: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
            address.mSelector = kAudioProcessPropertyIsRunningOutput
            guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &running) == noErr, running == 1 else { return false }
            var id: Unmanaged<CFString>?
            size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            address.mSelector = kAudioProcessPropertyBundleID
            guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &id) == noErr, let id = id?.takeRetainedValue() as String? else { return false }
            // Browsers play sound from a helper app. Safari's belongs to WebKit.
            return id.hasPrefix(bundleID) || (bundleID == "com.apple.Safari" && id.hasPrefix("com.apple.WebKit"))
        }
    }
}

/// Reads and presses buttons in another app. Needs the Accessibility permission.
private nonisolated struct Screen {
    let app: AXUIElement

    init(_ pid: pid_t) {
        app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)
    }

    func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return value
    }

    func text(_ element: AXUIElement, _ name: String) -> String { value(element, name) as? String ?? "" }
    func number(_ element: AXUIElement, _ name: String) -> Int? { value(element, name) as? Int }
    func role(_ element: AXUIElement) -> String { text(element, kAXRoleAttribute) }
    func classes(_ element: AXUIElement) -> [String] { value(element, "AXDOMClassList") as? [String] ?? [] }
    func children(_ element: AXUIElement) -> [AXUIElement] { value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    func press(_ element: AXUIElement) -> Bool { AXUIElementPerformAction(element, kAXPressAction as CFString) == .success }

    /// Depth first. `enters` says whether to look inside an element.
    func first(in element: AXUIElement, depth: Int = 0, enters: (AXUIElement) -> Bool = { _ in true }, where matches: (AXUIElement) -> Bool) -> AXUIElement? {
        if matches(element) { return element }
        guard depth < 60, enters(element) else { return nil }
        for child in children(element) {
            if let found = first(in: child, depth: depth + 1, enters: enters, where: matches) { return found }
        }
        return nil
    }
}

/// Repeats a check until it gives a value or time runs out.
private nonisolated func wait<T>(_ limit: Duration, for check: () -> T?) async -> T? {
    let clock = ContinuousClock(), deadline = clock.now + limit
    while true {
        if let value = check() { return value }
        guard clock.now < deadline, !Task.isCancelled else { return nil }
        try? await Task.sleep(for: .milliseconds(50))
    }
}

/// Spotify's Playback menu, which works while Spotify is in the background. Found by its shortcuts, not its words,
/// which are in the user's language.
private nonisolated enum SpotifyMenu {
    @concurrent static func run(_ command: MediaCommand, pid: pid_t, id: String) async -> MediaOutcome {
        let isPlaying = AudioOutput.isPlaying(id)
        // Play and Pause are one item, so pressing it in the wrong state would do the opposite.
        if command == .pause, !isPlaying { return .nothingToControl }
        if command == .resume, isPlaying { return .done }

        let screen = Screen(pid), right = 124, left = 123
        guard let bar = screen.value(screen.app, kAXMenuBarAttribute) else { return .failed }
        func item(_ key: Int, in items: [AXUIElement]) -> AXUIElement? {
            items.first { screen.number($0, kAXMenuItemCmdVirtualKeyAttribute) == key && screen.number($0, kAXMenuItemCmdModifiersAttribute) == 0 }
        }
        for menu in screen.children(bar as! AXUIElement).flatMap(screen.children) {
            let items = screen.children(menu)
            guard let next = item(right, in: items), let previous = item(left, in: items), let play = items.first else { continue }
            let button = switch command {
            case .resume, .pause: play
            case .next: next
            case .previous: previous
            }
            guard screen.value(button, kAXEnabledAttribute) as? Bool == true else { return .nothingToControl }
            guard screen.press(button) else { return .failed }
            guard command == .resume else { return .done }
            return await wait(.seconds(3)) { AudioOutput.isPlaying(id) ? true : nil } == true ? .done : .failed
        }
        return .failed
    }
}

/// The player on a YouTube page, in any browser. Found by YouTube's own class names, not its words, which are in the
/// user's language.
private nonisolated enum YouTubePage {
    private struct Player {
        let element: AXUIElement
        let isPlaying: Bool
    }

    @concurrent static func run(_ command: MediaCommand, pid: pid_t, id: String) async -> MediaOutcome {
        let screen = Screen(pid)
        let windows = screen.value(screen.app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        let tabs = windows.map { tabs(in: $0, screen) }
        guard windows.indices.contains(where: { isVideo(screen.text(windows[$0], kAXTitleAttribute)) || tabs[$0].contains { isVideo(screen.text($0, kAXTitleAttribute)) } }) else { return .nothingToControl }

        // Browsers built on Chromium share their pages only with assistive apps, and take two seconds to start.
        let access = "AXEnhancedUserInterface", had = screen.value(screen.app, access) as? Bool ?? false
        if !had { AXUIElementSetAttributeValue(screen.app, access as CFString, kCFBooleanTrue) }
        defer { if !had { AXUIElementSetAttributeValue(screen.app, access as CFString, kCFBooleanFalse) } }
        let patience: Duration = had ? .seconds(1.5) : .seconds(4)

        // Videos already in view.
        for window in windows where isVideo(screen.text(window, kAXTitleAttribute)) {
            guard let player = await wait(patience, for: { player(in: window, screen) }) else { continue }
            let outcome = await control(player, command, in: window, screen)
            if outcome != .nothingToControl { return outcome }
        }

        // Videos in other tabs. A tab shares its page only while it is in view.
        guard command == .resume || AudioOutput.isPlaying(id) else { return .nothingToControl }
        for (window, tabs) in zip(windows, tabs) {
            let title = screen.text(window, kAXTitleAttribute)
            let shown = tabs.first { screen.number($0, kAXValueAttribute) == 1 } ?? tabs.first { screen.text($0, kAXTitleAttribute) == title }
            for tab in tabs.filter({ $0 != shown && isVideo(screen.text($0, kAXTitleAttribute)) }).prefix(3) {
                guard !Task.isCancelled, screen.press(tab) else { continue }
                var outcome = MediaOutcome.nothingToControl
                if let player = await wait(patience, for: { player(in: window, screen) }) {
                    outcome = await control(player, command, in: window, screen)
                }
                // The user wants to see a video they asked to play. Otherwise go back to their page.
                if command != .resume || outcome != .done, let shown { _ = screen.press(shown) }
                if outcome != .nothingToControl { return outcome }
            }
        }
        return .nothingToControl
    }

    /// "Song - YouTube", which some browsers follow with "Audio playing". The home page is only "YouTube".
    private static func isVideo(_ title: String) -> Bool { title.contains(" - YouTube") }

    /// Tabs are radio buttons in most browsers. Some with a sidebar use plain buttons, but there bookmarks look the
    /// same, so plain buttons count only if there are no radio buttons.
    private static func tabs(in window: AXUIElement, _ screen: Screen) -> [AXUIElement] {
        var radios: [AXUIElement] = [], buttons: [AXUIElement] = []
        _ = screen.first(in: window, enters: { !["AXWebArea", kAXToolbarRole].contains(screen.role($0)) }) {
            switch screen.role($0) {
            case kAXRadioButtonRole: radios.append($0)
            case kAXButtonRole: buttons.append($0)
            default: break
            }
            return false
        }
        return radios.isEmpty ? buttons : radios
    }

    private static func player(in window: AXUIElement, _ screen: Screen) -> Player? {
        guard let page = screen.first(in: window, where: { screen.role($0) == "AXWebArea" && (screen.value($0, kAXURLAttribute) as? URL)?.host()?.hasSuffix("youtube.com") == true }),
              let element = screen.first(in: page, where: { screen.text($0, "AXDOMIdentifier") == "movie_player" }) else { return nil }
        let classes = screen.classes(element)
        guard classes.contains(where: { $0.hasSuffix("-mode") }) else { return nil }
        return Player(element: element, isPlaying: classes.contains("playing-mode"))
    }

    private static func control(_ player: Player, _ command: MediaCommand, in window: AXUIElement, _ screen: Screen) async -> MediaOutcome {
        let name: String
        switch command {
        case .resume:
            if player.isPlaying { return .done }
            name = "ytp-play-button"
        case .pause:
            guard player.isPlaying else { return .nothingToControl }
            name = "ytp-play-button"
        case .next: name = "ytp-next-button"
        case .previous: name = "ytp-prev-button"
        }
        guard let button = screen.first(in: player.element, where: { screen.classes($0).contains(name) }), screen.press(button) else { return .failed }
        guard command == .resume || command == .pause else { return .done }
        // It can load for a moment before it plays.
        let changed = await wait(.seconds(3)) { self.player(in: window, screen)?.isPlaying == (command == .resume) ? true : nil }
        return changed == true ? .done : .failed
    }
}

extension MediaCommand {
    var title: String {
        switch self {
        case .resume: L("Playing")
        case .pause: L("Paused")
        case .next: L("Next track")
        case .previous: L("Previous track")
        }
    }

    /// For agents, which always get English.
    var englishTitle: String {
        switch self {
        case .resume: "Playing"
        case .pause: "Paused"
        case .next: "Next track"
        case .previous: "Previous track"
        }
    }
}
