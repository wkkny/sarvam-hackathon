import SwiftUI
import VoxCore

/// Adds, replaces or deletes one API key.
struct KeyRow: View {
    let store: KeyStore
    let name: String, detail: String, site: String
    @Binding var hasKey: Bool
    /// Asked before deleting.
    let warning: (title: String, message: String)
    let refusal: String
    let check: (String) async throws -> Void
    let onChange: () -> Void

    @State private var key = ""
    @State private var status = Status.idle
    @State private var isEditing = false
    @State private var confirmsDelete = false

    private enum Status: Equatable { case idle, checking, failed(String) }

    var body: some View {
        if hasKey && !isEditing { saved } else { form }
    }

    private var saved: some View {
        ControlRow(name: name, detail: detail) {
            Icon(name: "checkmark.circle.fill").foregroundStyle(Color.good)
            Text(L("Configured")).role(.label).foregroundStyle(Color.good)
            Menu {
                Button(L("Edit"), systemImage: "square.and.pencil") {
                    status = .idle
                    isEditing = true
                }
                Button(L("Delete"), systemImage: "trash", role: .destructive) { confirmsDelete = true }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(Color.quiet).frame(width: 28, height: 28).contentShape(.rect)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help(L("Key options")).accessibilityLabel(L("Key options"))
        } below: {
            if case .failed(let message) = status { Text(message).role(.small).foregroundStyle(Color.danger) }
        }
        .confirmationDialog(warning.title, isPresented: $confirmsDelete) {
            Button(L("Delete key"), role: .destructive, action: delete)
        } message: {
            Text(warning.message)
        }
    }

    private var form: some View {
        ControlRow(name: name) {
            VoxField(prompt: hasKey ? L("Paste a new key to replace it") : L("Paste your key"), text: $key, isSecret: true).onSubmit(save)
            Button(L("Save"), action: save).buttonStyle(VoxButton(kind: .primary, height: 36)).disabled(trimmed.isEmpty || status == .checking)
            if hasKey { Button(L("Cancel"), action: stopEditing).buttonStyle(VoxButton(height: 36)).disabled(status == .checking) }
        } below: {
            HStack {
                switch status {
                case .idle: Text(store == .sarvam ? L("Stored in your keychain.") : detail).foregroundStyle(Color.quiet)
                case .checking: Text(L("Checking…")).foregroundStyle(Color.quiet)
                case .failed(let message): Text(message).foregroundStyle(Color.danger)
                }
                Spacer()
                Button(L("Get a key ↗")) { NSWorkspace.shared.open(URL(string: site)!) }.buttonStyle(.quiet)
            }
            .role(.small)
        }
    }

    private var trimmed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func stopEditing() {
        key = ""
        status = .idle
        isEditing = false
    }

    private func delete() {
        guard store.delete() else {
            status = .failed(L("Couldn't delete it from your keychain"))
            return
        }
        stopEditing()
        hasKey = false
        onChange()
    }

    private func save() {
        let candidate = trimmed
        guard !candidate.isEmpty, status != .checking else { return }
        status = .checking
        Task {
            do {
                try await check(candidate)
                guard store.save(candidate) else { throw VoxError.failed(L("Couldn't save to your keychain")) }
                hasKey = true
                stopEditing()
                onChange()
            } catch {
                let error = VoxError(error)
                status = .failed([.badKey, .badElevenLabsKey].contains(error) ? refusal : L(error.message))
            }
        }
    }
}

/// Who listens and who speaks. Shown once there is a key to choose with.
struct SpeechServiceRows: View {
    @AppStorage(SpeechService.listenKey) private var listener = SpeechService.sarvam
    @AppStorage(SpeechService.speakKey) private var speaker = SpeechService.sarvam
    @AppStorage(SpeechService.voiceKey) private var voice = ElevenLabsClient.standardVoice
    @State private var voices: [ElevenLabsClient.NamedVoice] = []

    private var services: [(SpeechService, String)] { [SpeechService.sarvam, .elevenLabs].map { ($0, $0.title) } }

    var body: some View {
        ControlRow(name: L("Speech to text")) {
            Segments(name: L("Speech to text"), options: services, selection: $listener).frame(maxWidth: 320)
        }
        .task(loadVoices)
        ControlRow(name: L("Text to speech")) {
            Segments(name: L("Text to speech"), options: services, selection: $speaker).frame(maxWidth: 320)
        }
        // Without permission to read voices, the standard one is used.
        if speaker == .elevenLabs, !voices.isEmpty {
            ControlRow(name: L("ElevenLabs voice")) {
                Dropdown(name: L("ElevenLabs voice"), options: voices.map { ($0.voice_id, $0.name) }, selection: $voice)
            }
        }
    }

    private func loadVoices() async {
        guard let key = KeyStore.elevenLabs.load(), let found = try? await ElevenLabsClient(key: key).voices() else { return }
        // A voice deleted from the account cannot speak.
        if !found.isEmpty, !found.contains(where: { $0.voice_id == voice }) { voice = found.contains { $0.voice_id == ElevenLabsClient.standardVoice } ? ElevenLabsClient.standardVoice : found[0].voice_id }
        voices = found
    }
}
