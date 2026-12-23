import AppKit
import ApplicationServices
import VoxCore

/// Plays a song in the Spotify app: opens its search, then presses play on the top result.
///
/// Spotify's own API is not used. Its policy bans voice control, and each user would need a developer account.
/// Pressing the button needs the Accessibility permission. If Spotify changes its page, the search still opens.
enum Spotify {
    enum Outcome: Equatable, Sendable {
        case playing(String)
        /// The search is open, but nothing was pressed.
        case searched, needsPermission
        case notInstalled
    }

    static let bundleID = "com.spotify.client"

    static func play(_ query: String) async throws -> Outcome {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return .notInstalled }
        let isAllowed = Accessibility.isAllowed
        let previous = NSWorkspace.shared.frontmostApplication
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        let before = if isAllowed, let running { await Page.read(running.processIdentifier) } else { Page?.none }

        guard let opened = try? await NSWorkspace.shared.open([SearchURL.spotify(query)], withApplicationAt: app, configuration: .init()) else { return .searched }
        guard isAllowed else {
            Accessibility.askOnce()
            return .needsPermission
        }
        guard let song = try await Page.play(query, in: opened.processIdentifier, before: before, isStarting: running == nil, timeout: running == nil ? .seconds(15) : .seconds(5)) else { return .searched }
        // Opening the search brings Spotify forward. Go back to what the user was doing.
        if let previous, previous.processIdentifier != opened.processIdentifier, NSWorkspace.shared.frontmostApplication?.processIdentifier == opened.processIdentifier {
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(previous.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        }
        return .playing(song)
    }
}

/// What Spotify's search page shows. Read away from the main thread, because Spotify can be slow to reply.
/// Relies on the page's ids and layout, not its words, which are in the user's language.
private nonisolated struct Page: Sendable {
    let query: String
    let results: [String]

    /// The page Spotify shows now. It takes a moment to appear the first time.
    @concurrent static func read(_ pid: pid_t) async -> Page? {
        let reader = Reader(pid)
        for _ in 0..<10 {
            if let page = reader.page()?.page { return page }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    /// Returns the name of what it played, or nil if nothing could be played in time.
    @concurrent static func play(_ query: String, in pid: pid_t, before: Page?, isStarting: Bool, timeout: Duration) async throws -> String? {
        let reader = Reader(pid), clock = ContinuousClock(), deadline = clock.now + timeout
        let query = plain(query)
        var arrived: ContinuousClock.Instant?
        while clock.now < deadline {
            try Task.checkCancellation()
            // The search box changes first, while the old results are still showing.
            if let (page, rows) = reader.page(), page.query == query, !page.results.isEmpty {
                let since = arrived ?? clock.now
                arrived = since
                let isFresh = before.map { $0.query == query || $0.results != page.results } ?? isStarting
                if isFresh || clock.now - since > .seconds(1.5) {
                    for row in rows {
                        guard let button = reader.playButton(in: row) else { continue }
                        // It is playing already, and pressing would pause it.
                        if reader.text(button, kAXTitleAttribute).hasPrefix("Pause") { return reader.text(row, kAXTitleAttribute) }
                        guard AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else { return nil }
                        return reader.text(row, kAXTitleAttribute)
                    }
                }
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    /// Spotify shows the spaces in a search it was sent as "+".
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "+", with: " ").trimmingCharacters(in: .whitespaces).lowercased()
    }

    private struct Reader {
        let app: AXUIElement

        init(_ pid: pid_t) {
            app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 1)
        }

        /// Spotify shares its page only with assistive apps, so say we are one. It returns an error, but works.
        private func askForPage() {
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }

        func page() -> (page: Page, rows: [AXUIElement])? {
            guard let bar = first(in: app, where: { text($0, "AXDOMIdentifier") == "global-nav-bar" }),
                  let box = first(in: bar, where: { text($0, kAXRoleAttribute) == kAXComboBoxRole }) else {
                askForPage()
                return nil
            }
            var rows: [AXUIElement] = []
            if let main = first(in: app, where: { text($0, "AXDOMIdentifier") == "main-view" }),
               let results = first(in: main, where: { text($0, "AXDOMIdentifier") == "searchPage" }),
               let table = first(in: results, where: { text($0, kAXRoleAttribute) == kAXTableRole }) {
                rows = children(table).filter { text($0, kAXRoleAttribute) == kAXRowRole }
            }
            return (Page(query: plain(text(box, kAXValueAttribute)), results: rows.map { text($0, kAXTitleAttribute) }), rows)
        }

        /// Play sits on the artwork, before the name. In the top result it is the last button instead.
        func playButton(in row: AXUIElement) -> AXUIElement? {
            var last: AXUIElement?, beforeName: AXUIElement?, seenName = false
            _ = first(in: row) {
                switch text($0, kAXRoleAttribute) {
                case kAXButtonRole:
                    last = $0
                    if !seenName, beforeName == nil { beforeName = $0 }
                case "AXLink": seenName = true
                default: break
                }
                return false
            }
            return beforeName ?? last
        }

        func text(_ element: AXUIElement, _ name: String) -> String { value(element, name) as? String ?? "" }

        private func children(_ element: AXUIElement) -> [AXUIElement] { value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }

        private func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(element, name as CFString, &value)
            return value
        }

        private func first(in element: AXUIElement, depth: Int = 0, where matches: (AXUIElement) -> Bool) -> AXUIElement? {
            if matches(element) { return element }
            guard depth < 40 else { return nil }
            for child in children(element) {
                if let found = first(in: child, depth: depth + 1, where: matches) { return found }
            }
            return nil
        }
    }
}
