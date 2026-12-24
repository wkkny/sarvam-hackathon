import SwiftUI
import VoxCore

struct SettingsPage: View {
    @Bindable var model: AppModel
    @AppStorage(PillPosition.key) private var position = PillPosition.bottom
    @AppStorage(AnswerLanguage.key) private var language = AnswerLanguage.spoken
    @AppStorage(Speaker.agentKey) private var speaksForAgents = true
    @AppStorage(Speaker.key) private var speaksAnswers = true
    @AppStorage(DockIcon.key) private var hidesDockIcon = false
    @State private var hasTool = CommandLineTool.isInstalled
    @State private var toolFailed = false
    @State private var scrollsNext = false

    var body: some View {
        ScrollViewReader { scroll in
            page
                .onChange(of: model.goesToProjects, initial: true) {
                    if model.goesToProjects { (model.goesToProjects, scrollsNext) = (false, true) }
                }
                // On the next pass, because a page that has only just opened has no layout to scroll yet.
                .onChange(of: scrollsNext) {
                    if scrollsNext { scroll.scrollTo("projects", anchor: .init(x: 0, y: 0.04)) }
                    scrollsNext = false
                }
        }
    }

    private var page: some View {
        PageLayout(title: L("Settings")) {
            KeyRow(store: .sarvam, name: L("Sarvam key"), detail: L("Your voice, words and app names go to Sarvam."), site: "https://indus.sarvam.ai", hasKey: $model.hasKey,
                   warning: (L("Delete your Sarvam key?"), L("Vox stops working until you add a key again. The key itself stays active in your Sarvam account.")),
                   refusal: L("Sarvam didn't accept this key"), check: { try await SarvamClient(key: $0).validateKey() }, onChange: model.onKeyChange)
            KeyRow(store: .elevenLabs, name: L("ElevenLabs key"), detail: L("Optional, for speech only."), site: "https://elevenlabs.io/app/settings/api-keys", hasKey: $model.hasElevenLabsKey,
                   warning: (L("Delete your ElevenLabs key?"), L("Vox goes back to Sarvam for speech. The key itself stays active in your ElevenLabs account.")),
                   refusal: L("ElevenLabs didn't accept this key"), check: { try await ElevenLabsClient(key: $0).validateKey() }, onChange: model.onKeyChange)
            if model.hasElevenLabsKey { SpeechServiceRows() }
            AgentRows()
            ProjectRows(store: model.projects).id("projects")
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
}

extension AnswerLanguage {
    static let key = "answerLanguage"
    static var saved: AnswerLanguage { UserDefaults.standard.string(forKey: key).flatMap(Self.init) ?? .spoken }
}
