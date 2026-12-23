import SwiftUI
import VoxCore

struct SettingsPage: View {
    @Bindable var model: AppModel
    @AppStorage(PillPosition.key) private var position = PillPosition.bottom
    @AppStorage(AnswerLanguage.key) private var language = AnswerLanguage.spoken
    @State private var key = ""
    @State private var status: Status = .idle

    enum Status: Equatable { case idle, checking, saved, failed(String) }

    var body: some View {
        PageLayout(title: "Settings") {
            PageSection(name: "Sarvam key") {
                HStack(spacing: 8) {
                    VoxField(prompt: model.hasKey ? "Paste a new key to replace it" : "Paste your key", text: $key, isSecret: true).onSubmit(save)
                    Button("Save", action: save).buttonStyle(VoxButton(kind: .primary, height: 36)).disabled(trimmed.isEmpty || status == .checking)
                }
                HStack {
                    statusText
                    Spacer()
                    Button("Get a key ↗") { NSWorkspace.shared.open(URL(string: "https://indus.sarvam.ai")!) }.buttonStyle(.quiet)
                }
                .role(.small).padding(.top, 8)
            }
            PageSection(name: "Shortcut") { ShortcutSetupView(setup: model.setup) }
            PageSection(name: "Answer language") {
                Dropdown(name: "Answer language", options: AnswerLanguage.allCases.map { ($0, $0.title) }, selection: $language)
                Text("The language Vox answers questions in. You can still speak in any language.")
                    .role(.small).foregroundStyle(Color.quiet).padding(.top, 8)
            }
            PageSection(name: "Pill position") {
                Segments(name: "Pill position", options: PillPosition.allCases.map { ($0, $0.rawValue.capitalized) }, selection: $position)
                    .frame(maxWidth: 400)
            }
            PageSection(name: "Privacy") {
                Toggle(isOn: Bindable(model.library).keepsHistory) { Text("Keep history") }.toggleStyle(VoxSwitch())
                Text("History, words and your Later list stay on this Mac. While you hold the shortcut, your voice goes to Sarvam along with your words and app names, to help it spell them.")
                    .role(.small).foregroundStyle(Color.quiet).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 560, alignment: .leading).padding(.top, 6)
            }
        }
    }

    private var trimmed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder private var statusText: some View {
        switch status {
        case .idle: Text(model.hasKey ? "A key is saved in your keychain." : "Stored in your keychain.").foregroundStyle(Color.quiet)
        case .checking: Text("Checking…").foregroundStyle(Color.quiet)
        case .saved: Text("Saved. The key works.")
        case .failed(let message): Text(message).foregroundStyle(Color.danger)
        }
    }

    private func save() {
        let candidate = trimmed
        guard !candidate.isEmpty, status != .checking else { return }
        status = .checking
        Task {
            do {
                try await SarvamClient(key: candidate).validateKey()
                guard KeyStore.save(candidate) else { throw VoxError.failed("Couldn't save to your keychain") }
                key = ""
                model.hasKey = true
                status = .saved
                model.onKeyChange()
            } catch {
                let error = VoxError(error)
                status = .failed(error == .badKey ? "Sarvam didn't accept this key" : error.message)
            }
        }
    }
}

extension AnswerLanguage {
    static let key = "answerLanguage"
    static var saved: AnswerLanguage { UserDefaults.standard.string(forKey: key).flatMap(Self.init) ?? .spoken }
}
