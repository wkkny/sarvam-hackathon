import SwiftUI
import VoxCore

struct SettingsPage: View {
    @Bindable var model: AppModel
    @AppStorage(PillPosition.key) private var position = PillPosition.bottom
    @AppStorage(AnswerLanguage.key) private var language = AnswerLanguage.spoken
    @State private var key = ""
    @State private var status: Status = .idle
    @State private var isEditing = false
    @State private var confirmsDelete = false

    enum Status: Equatable { case idle, checking, failed(String) }

    var body: some View {
        PageLayout(title: "Settings") {
            PageSection(name: "Sarvam key") { if model.hasKey && !isEditing { savedKey } else { keyForm } }
            PageSection(name: "Shortcut") { ShortcutSetupView(setup: model.setup) }
            PageSection(name: "Answer language") {
                Dropdown(name: "Answer language", options: AnswerLanguage.allCases.map { ($0, $0.title) }, selection: $language)
                Text("Auto-detect answers in the language you speak. Whatever you pick, you can still speak in any language.")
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

    private var savedKey: some View {
        HStack(spacing: 6) {
            Icon(name: "checkmark.circle.fill").foregroundStyle(Color.good)
            Text("Configured").role(.label).foregroundStyle(Color.good)
            if case .failed(let message) = status { Text(message).role(.small).foregroundStyle(Color.danger).padding(.leading, 6) }
            Spacer()
            Menu {
                Button("Edit", systemImage: "square.and.pencil") {
                    status = .idle
                    isEditing = true
                }
                Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(Color.quiet).frame(width: 28, height: 28).contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("Key options").accessibilityLabel("Key options")
        }
        .frame(height: 28)
        .confirmationDialog("Delete your Sarvam key?", isPresented: $confirmsDelete) {
            Button("Delete key", role: .destructive, action: delete)
        } message: {
            Text("Vox stops working until you add a key again. The key itself stays active in your Sarvam account.")
        }
    }

    @ViewBuilder private var keyForm: some View {
        HStack(spacing: 8) {
            VoxField(prompt: model.hasKey ? "Paste a new key to replace it" : "Paste your key", text: $key, isSecret: true).onSubmit(save)
            Button("Save", action: save).buttonStyle(VoxButton(kind: .primary, height: 36)).disabled(trimmed.isEmpty || status == .checking)
            if model.hasKey { Button("Cancel", action: stopEditing).buttonStyle(VoxButton(height: 36)).disabled(status == .checking) }
        }
        HStack {
            switch status {
            case .idle: Text("Stored in your keychain.").foregroundStyle(Color.quiet)
            case .checking: Text("Checking…").foregroundStyle(Color.quiet)
            case .failed(let message): Text(message).foregroundStyle(Color.danger)
            }
            Spacer()
            Button("Get a key ↗") { NSWorkspace.shared.open(URL(string: "https://indus.sarvam.ai")!) }.buttonStyle(.quiet)
        }
        .role(.small).padding(.top, 8)
    }

    private var trimmed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func stopEditing() {
        key = ""
        status = .idle
        isEditing = false
    }

    private func delete() {
        guard KeyStore.delete() else {
            status = .failed("Couldn't delete it from your keychain")
            return
        }
        stopEditing()
        model.hasKey = false
        model.onKeyChange()
    }

    private func save() {
        let candidate = trimmed
        guard !candidate.isEmpty, status != .checking else { return }
        status = .checking
        Task {
            do {
                try await SarvamClient(key: candidate).validateKey()
                guard KeyStore.save(candidate) else { throw VoxError.failed("Couldn't save to your keychain") }
                model.hasKey = true
                stopEditing()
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
