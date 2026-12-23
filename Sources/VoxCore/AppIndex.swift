import Foundation

public struct InstalledApp: Equatable, Sendable {
    public let name: String
    public let url: URL
    public init(name: String, url: URL) { self.name = name; self.url = url }
}

/// Apps on this Mac, matched by spoken name.
public struct AppIndex: Sendable {
    public let apps: [InstalledApp]

    public init(apps: [InstalledApp]) { self.apps = apps }

    static let nicknames = [
        "chrome": "googlechrome", "vscode": "visualstudiocode", "code": "visualstudiocode",
        "word": "microsoftword", "excel": "microsoftexcel", "powerpoint": "microsoftpowerpoint",
        "teams": "microsoftteams", "zoom": "zoomus", "settings": "systemsettings",
        "systempreferences": "systemsettings", "edge": "microsoftedge", "brave": "bravebrowser",
    ]

    public static func scan() -> AppIndex {
        let folders = [
            URL(filePath: "/Applications"), URL(filePath: "/Applications/Utilities"),
            URL(filePath: "/System/Applications"), URL(filePath: "/System/Applications/Utilities"),
            URL(filePath: "/System/Library/CoreServices/Finder.app"),
            // Safari lives in a separate system volume.
            URL(filePath: "/System/Cryptexes/App/System/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications"),
        ]
        var seen = Set<String>()
        var apps: [InstalledApp] = []
        for folder in folders {
            let items = folder.pathExtension == "app"
                ? [folder]
                : (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for url in items where url.pathExtension == "app" {
                let name = url.deletingPathExtension().lastPathComponent
                if seen.insert(name.lowercased()).inserted { apps.append(.init(name: name, url: url)) }
            }
        }
        return AppIndex(apps: apps.sorted { $0.name < $1.name })
    }

    /// One result is a clear match. Several means the user should choose. Empty means nothing is close.
    public func matches(_ spoken: String) -> [InstalledApp] {
        var key = Self.normalize(spoken)
        guard !key.isEmpty else { return [] }
        let keyed = apps.map { (app: $0, key: Self.normalize($0.name)) }
        func pick(_ test: (String) -> Bool) -> [InstalledApp] { keyed.filter { test($0.key) }.map(\.app) }

        let exact = pick { $0 == key }
        if !exact.isEmpty { return exact }
        if let full = Self.nicknames[key] {
            key = full
            let nicknamed = pick { $0 == full }
            if !nicknamed.isEmpty { return nicknamed }
        }
        guard key.count >= 3 else { return [] }
        let prefixed = pick { $0.hasPrefix(key) }
        if !prefixed.isEmpty { return Array(prefixed.prefix(5)) }
        let containing = pick { $0.contains(key) }
        if !containing.isEmpty { return Array(containing.prefix(5)) }
        // Speech can be a letter off, such as "Slot" for "Slack". Only near misses on longer names count.
        guard key.count >= 5 else { return [] }
        return Array(pick { abs($0.count - key.count) <= 1 && Self.distance($0, key) <= 1 }.prefix(5))
    }

    static func normalize(_ name: String) -> String {
        String(name.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains).map(Character.init))
    }

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in a.indices {
            var previous = row[0]
            row[0] = i + 1
            for j in b.indices {
                let cost = min(previous + (a[i] == b[j] ? 0 : 1), row[j] + 1, row[j + 1] + 1)
                previous = row[j + 1]
                row[j + 1] = cost
            }
        }
        return row[b.count]
    }
}

public enum Keyterms {
    static let sites = ["YouTube", "Amazon", "Google Maps", "GitHub", "Wikipedia", "Google", "resume", "PDF", "assignment"]
    static let commonApps = [
        "Slack", "Safari", "Google Chrome", "WhatsApp", "Spotify", "Notion", "Figma", "Visual Studio Code", "Cursor",
        "Xcode", "Discord", "Telegram", "Zoom", "Arc", "Notes", "Calendar", "Mail", "Photos", "Terminal", "Music",
    ]

    /// Sarvam accepts 50. Leaves room for sites and common apps.
    public static let maximumOwnWords = 30

    /// The user's own words, then site names and well-known apps they have.
    public static func list(for index: AppIndex, words: [Word] = []) -> [String] {
        let installed = Set(index.apps.map { AppIndex.normalize($0.name) })
        return words.prefix(maximumOwnWords).map(\.text) + sites + commonApps.filter { app in installed.contains { $0.hasPrefix(AppIndex.normalize(app)) } }
    }
}
