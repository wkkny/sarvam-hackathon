import SwiftUI
import VoxCore

struct SettingsPage: View {
    @Bindable var model: AppModel
    @AppStorage(PillPosition.key) private var position = PillPosition.bottom
    @AppStorage(AnswerLanguage.key) private var language = AnswerLanguage.spoken
    @AppStorage(Speaker.agentKey) private var speaksForAgents = true
    @AppStorage(Speaker.key) private var speaksAnswers = true
    @AppStorage(DockIcon.key) private var hidesDockIcon = false
    @State private var key = ""
    @State private var status: Status = .idle
    @State private var isEditing = false
    @State private var confirmsDelete = false
    @State private var hasTool = CommandLineTool.isInstalled
    @State private var toolFailed = false

    enum Status: Equatable { case idle, checking, failed(String) }

    var body: some View {
        PageLayout(title: L("Settings")) {
            if model.hasKey && !isEditing { savedKey } else { keyForm }
            ShortcutSetupView(setup: model.setup)
            ShortcutSetupView(setup: model.dictation)
            if model.warnsAboutFn { FnNotice() }
            ControlRow(name: L("Theme"), detail: L("Changes this window. The pill is always black.")) {
                Dropdown(name: L("Theme"), options: Theme.allCases.map { ($0, $0.title) }, selection: Bindable(Look.shared).theme)
            }
            ControlRow(name: L("Appearance")) {
                Segments(name: L("Appearance"), options: Look.Appearance.allCases.map { ($0, $0.title) }, selection: Bindable(Look.shared).appearance)
                    .frame(maxWidth: 320)
            }
            ControlRow(name: L("App language")) {
                Dropdown(name: L("App language"), options: AnswerLanguage.allCases.map { ($0, $0 == .spoken ? L("Same as this Mac") : $0.title) },
                         selection: Binding(get: { Localizer.shared.choice }, set: { Localizer.shared.choose($0) }))
            }
            ControlRow(name: L("Answer language"), detail: L("Questions in English get English answers.")) {
                Dropdown(name: L("Answer language"), options: AnswerLanguage.allCases.map { ($0, $0 == .spoken ? L("Auto-detect") : $0.title) }, selection: $language)
            }
            ControlRow(name: L("Microphone"), detail: L("Auto avoids Bluetooth earbuds, so they keep sounding clear.")) {
                Dropdown(name: L("Microphone"), options: Microphone.shared.options, selection: Bindable(Microphone.shared).picked)
            }
            .task { await Microphone.shared.watch() }
            ControlRow(name: L("Speak answers"), detail: L("When you ask out loud.")) {
                Toggle(L("Speak answers"), isOn: $speaksAnswers).labelsHidden().toggleStyle(VoxSwitch())
            }
            ControlRow(name: L("Speak for agents"), detail: L("When an agent asks or says something.")) {
                Toggle(L("Speak for agents"), isOn: $speaksForAgents).labelsHidden().toggleStyle(VoxSwitch())
            }
            ControlRow(name: L("Pill position")) {
                Segments(name: L("Pill position"), options: PillPosition.allCases.map { ($0, $0.shortTitle) }, selection: $position)
                    .frame(maxWidth: 320)
            }
            ControlRow(name: L("Hide Dock icon"), detail: L("Vox stays in the menu bar. Open this window from there.")) {
                Toggle(L("Hide Dock icon"), isOn: $hidesDockIcon).labelsHidden().toggleStyle(VoxSwitch())
                    .onChange(of: hidesDockIcon) { DockIcon.apply() }
            }
            commandLine
            ControlRow(name: L("Keep history"), detail: L("Stays on this Mac.")) {
                Toggle(L("Keep history"), isOn: Bindable(model.library).keepsHistory).labelsHidden().toggleStyle(VoxSwitch())
            }
        }
    }

    private var commandLine: some View {
        ControlRow(name: L("Command line tool"),
                   detail: hasTool ? L("If Terminal can't find vox, add ~/.local/bin to your PATH.") : L("Lets coding agents use Vox.")) {
            if hasTool {
                Icon(name: "checkmark.circle.fill").foregroundStyle(Color.good)
                Text(L("Installed")).role(.label).foregroundStyle(Color.good)
                Button(L("Remove")) {
                    CommandLineTool.remove()
                    hasTool = CommandLineTool.isInstalled
                }
                .buttonStyle(.secondary).padding(.leading, 4)
            } else {
                Button(L("Install")) {
                    toolFailed = !CommandLineTool.install()
                    hasTool = CommandLineTool.isInstalled
                }
                .buttonStyle(.secondary)
            }
        } below: {
            if toolFailed { Text(L("Couldn't install it. Check whether ~/.local/bin/vox already exists.")).role(.small).foregroundStyle(Color.danger) }
        }
    }

    private var savedKey: some View {
        ControlRow(name: L("Sarvam key"), detail: L("Your voice, words and app names go to Sarvam.")) {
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
        .confirmationDialog(L("Delete your Sarvam key?"), isPresented: $confirmsDelete) {
            Button(L("Delete key"), role: .destructive, action: delete)
        } message: {
            Text(L("Vox stops working until you add a key again. The key itself stays active in your Sarvam account."))
        }
    }

    private var keyForm: some View {
        ControlRow(name: L("Sarvam key")) {
            VoxField(prompt: model.hasKey ? L("Paste a new key to replace it") : L("Paste your key"), text: $key, isSecret: true).onSubmit(save)
            Button(L("Save"), action: save).buttonStyle(VoxButton(kind: .primary, height: 36)).disabled(trimmed.isEmpty || status == .checking)
            if model.hasKey { Button(L("Cancel"), action: stopEditing).buttonStyle(VoxButton(height: 36)).disabled(status == .checking) }
        } below: {
            HStack {
                switch status {
                case .idle: Text(L("Stored in your keychain.")).foregroundStyle(Color.quiet)
                case .checking: Text(L("Checking…")).foregroundStyle(Color.quiet)
                case .failed(let message): Text(message).foregroundStyle(Color.danger)
                }
                Spacer()
                Button(L("Get a key ↗")) { NSWorkspace.shared.open(URL(string: "https://indus.sarvam.ai")!) }.buttonStyle(.quiet)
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
        guard KeyStore.delete() else {
            status = .failed(L("Couldn't delete it from your keychain"))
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
                guard KeyStore.save(candidate) else { throw VoxError.failed(L("Couldn't save to your keychain")) }
                model.hasKey = true
                stopEditing()
                model.onKeyChange()
            } catch {
                let error = VoxError(error)
                status = .failed(error == .badKey ? L("Sarvam didn't accept this key") : L(error.message))
            }
        }
    }
}

extension AnswerLanguage {
    static let key = "answerLanguage"
    static var saved: AnswerLanguage { UserDefaults.standard.string(forKey: key).flatMap(Self.init) ?? .spoken }
}
