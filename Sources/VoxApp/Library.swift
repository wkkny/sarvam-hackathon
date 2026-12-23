import Foundation
import Observation
import VoxCore

struct HistoryItem: Codable, Identifiable {
    enum Kind: String, Codable { case web, site, app, file, answer, later, word, media, dictation, agent, unknown }
    var id = UUID()
    var date = Date.now
    /// What the user said, or an agent's message.
    let command: String
    let kind: Kind
    /// What happened, such as "Opened YouTube". For answers, the answer itself.
    let outcome: String
    /// Milliseconds from letting go of the shortcut to done.
    var wait: Int?
    /// Who said it and the full text, for messages from agents.
    var sender: String?
    var details: String?

    /// An agent's message and dictated text were never commands.
    var canRunAgain: Bool { ![.agent, .dictation].contains(kind) }
}

struct LaterItem: Codable, Identifiable {
    var id = UUID()
    var date = Date.now
    let text: String
}

/// Everything Vox remembers. Kept in one file on this Mac.
@Observable
final class Library {
    private struct Contents: Codable {
        var history: [HistoryItem] = []
        var later: [LaterItem] = []
        var words: [Word] = []
        var ignoredSuggestions: [String] = []
        var keepsHistory = true
    }

    private var contents = Contents() { didSet { save() } }
    private let file: URL?

    static let standardFile = URL.applicationSupportDirectory.appending(path: "Vox/library.json")

    /// Pass nil to keep everything in memory, for snapshots.
    init(file: URL? = Library.standardFile) {
        self.file = file
        guard let file, let data = try? Data(contentsOf: file) else { return }
        if let saved = try? JSONDecoder().decode(Contents.self, from: data) {
            contents = saved
        } else {
            // Never overwrite a file we cannot read.
            try? FileManager.default.moveItem(at: file, to: file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970)).json"))
        }
    }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(contents) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? data.write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    // MARK: History

    var history: [HistoryItem] { contents.history }

    var keepsHistory: Bool {
        get { contents.keepsHistory }
        set { contents.keepsHistory = newValue }
    }

    func record(_ item: HistoryItem) {
        guard keepsHistory else { return }
        contents.history = Array(([item] + contents.history).prefix(500))
    }

    func removeHistory(_ item: HistoryItem) { contents.history.removeAll { $0.id == item.id } }
    func clearHistory() { contents.history = [] }

    /// The usual wait over recent spoken commands, in seconds.
    var usualWait: Double? {
        let waits = contents.history.filter { $0.kind != .dictation }.compactMap(\.wait).prefix(50).sorted()
        return waits.count >= 3 ? Double(waits[waits.count / 2]) / 1000 : nil
    }

    // MARK: Later

    var later: [LaterItem] { contents.later }
    func saveForLater(_ text: String) { contents.later.insert(.init(text: text), at: 0) }
    func finish(_ item: LaterItem) { contents.later.removeAll { $0.id == item.id } }

    // MARK: Words

    var words: [Word] { contents.words }

    /// Adds a word, or replaces it if Vox already knows it.
    func add(_ word: Word) {
        contents.words = [word] + contents.words.filter { $0.id != word.id }
    }

    func remove(_ word: Word) { contents.words.removeAll { $0.id == word.id } }

    var suggestions: [String] {
        let known = contents.words.map(\.text) + contents.ignoredSuggestions + Keyterms.list(for: .init(apps: []))
        return WordSuggestions.find(in: contents.history.filter { ![.agent, .dictation].contains($0.kind) }.map(\.command), known: known)
    }

    func ignoreSuggestion(_ word: String) { contents.ignoredSuggestions.append(word) }
}
