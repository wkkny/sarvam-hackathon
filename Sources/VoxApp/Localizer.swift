import Foundation
import Observation
import VoxCore

/// Text for the interface in the user's language. The English text is the key.
///
/// Translations are in Resources/Languages. The language can change while Vox is open, so this does not use
/// macOS's own string files, which are chosen once when an app starts.
@Observable
final class Localizer {
    static let shared = Localizer()
    static let key = "appLanguage"

    /// `.spoken` means the same language as this Mac.
    private(set) var choice = UserDefaults.standard.string(forKey: key).flatMap(AnswerLanguage.init) ?? .spoken
    private var table: [String: String] = [:]

    private init() { table = Self.table(for: language) }

    var language: AnswerLanguage { choice == .spoken ? Self.macLanguage : choice }

    /// For dates and times. Digits stay the same in every language.
    var locale: Locale { Locale(identifier: "\(language.localeCode)_IN@numbers=latn") }

    /// Tight letter spacing suits large Latin type, but breaks the joins in Indian scripts.
    var usesLatinScript: Bool { [.english, .hinglish].contains(language) }

    func choose(_ choice: AnswerLanguage) {
        self.choice = choice
        UserDefaults.standard.set(choice.rawValue, forKey: Self.key)
        table = Self.table(for: language)
    }

    func text(_ english: String, _ values: [String]) -> String {
        Self.fill(table[english] ?? english, values)
    }

    /// Names in a sentence, such as "WhatsApp, Discord and Notes".
    func list(_ names: [String]) -> String {
        guard language == .hinglish else {
            let formatter = ListFormatter()
            formatter.locale = locale
            return formatter.string(from: names) ?? names.joined(separator: ", ")
        }
        return names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " aur " + names[names.count - 1]
    }

    static func fill(_ text: String, _ values: [String]) -> String {
        var text = text
        for value in values {
            guard let slot = text.range(of: "%@") else { break }
            text.replaceSubrange(slot, with: value)
        }
        return text
    }

    private static var macLanguage: AnswerLanguage {
        let code = Locale.preferredLanguages.first.flatMap { Locale(identifier: $0).language.languageCode?.identifier }
        return AnswerLanguage.allCases.first { ![.spoken, .hinglish].contains($0) && $0.localeCode == code } ?? .english
    }

    private static func table(for language: AnswerLanguage) -> [String: String] {
        guard language != .english else { return [:] }
        // In the app bundle, or in the repo when running a debug build.
        let folders = [Bundle.main.resourceURL?.appending(path: "Languages"), URL(filePath: "Resources/Languages")].compactMap(\.self)
        for folder in folders {
            if let data = try? Data(contentsOf: folder.appending(path: "\(language.rawValue).json")),
               let table = try? JSONDecoder().decode([String: String].self, from: data) { return table }
        }
        return [:]
    }
}

/// The interface text for `english`, with each `%@` filled in.
func L(_ english: String, _ values: String...) -> String { Localizer.shared.text(english, values) }
