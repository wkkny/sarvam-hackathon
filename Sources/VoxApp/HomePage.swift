import SwiftUI

struct HomePage: View {
    let model: AppModel
    @State private var typed = ""

    var body: some View {
        PageLayout {
            statement
            if model.warnsAboutFn { FnNotice() }
            if !model.hasKey || model.micStatus != .authorized { setupSteps }
            ControlRow(name: L("Type instead")) {
                VoxField(prompt: "Slack kholo", text: $typed, icon: "chevron.right").onSubmit(runTyped)
                Button(L("Run"), action: runTyped).buttonStyle(VoxButton(kind: .primary, height: 36))
                    .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty || !model.hasKey)
            }
            if model.library.history.isEmpty { examples } else { recent }
        }
    }

    /// Says how to start, then becomes the user's words while they speak.
    private var statement: some View {
        VStack(alignment: .leading, spacing: Localizer.shared.usesLatinScript ? 4 : 10) {
            Group {
                if let spoken { Text(spoken).role(.statement).lineLimit(2).minimumScaleFactor(0.55) } else { instruction }
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .bottomLeading)
            Text(detail).font(Typeface.text.font(14)).foregroundStyle(Color.quiet)
            if model.dictation.isOn { dictation.padding(.top, 8) }
        }
        .accessibilityElement(children: .combine)
    }

    /// "Hold Right ⌥ to dictate".
    private var dictation: some View {
        let parts = Self.around(L("Hold %@ to dictate"))
        return HStack(spacing: 6) {
            if let before = parts.first, !before.isEmpty { Text(before) }
            Keycaps(labels: model.dictation.shortcut.keycaps, isActive: false)
            if parts.count > 1, !parts[1].isEmpty { Text(parts[1]) }
        }
        .role(.label)
    }

    /// Each language puts the keys in its own place, so split its sentence around them.
    private static func around(_ sentence: String) -> [String] { sentence.components(separatedBy: "%@").map { $0.trimmingCharacters(in: .whitespaces) } }

    /// "Hold fn and speak", with the shortcut drawn as keys. Uses the largest size that fits on one line.
    private var instruction: some View {
        let parts = Self.around(L("Hold %@ and speak"))
        return ViewThatFits(in: .horizontal) {
            ForEach([40, 34, 28, 22] as [CGFloat], id: \.self) { size in
                HStack(spacing: size * 0.25) {
                    if let before = parts.first, !before.isEmpty { Text(before) }
                    Keycaps(labels: model.setup.shortcut.keycaps, isActive: false, size: .headline(size))
                    if parts.count > 1, !parts[1].isEmpty { Text(parts[1]) }
                }
                .font(Typeface.serif.font(size, weight: 500)).tracking(TextRole.statement.tracking)
                .lineLimit(1).fixedSize()
            }
        }
    }

    /// What Vox is hearing or has just done, or nil when it is waiting.
    private var spoken: String? {
        switch model.pill.state {
        case .listening: model.pill.isDictating ? L("Dictating") : L("Listening")
        case .live(let text): text
        case .result(let line, _): line.text
        case .notice(_, let title, _): title
        case .summary(let lines, _): lines.map { $0.label ?? $0.text }.joined(separator: " · ")
        default: nil
        }
    }

    private var detail: String {
        if model.isRecording { return L("Let go when you're done.") }
        if let wait = model.library.usualWait {
            return L("Works in any app. Usually done %@ seconds after you let go.", wait.formatted(.number.precision(.fractionLength(2))))
        }
        return L("Works in any app, in Hindi, English and other Indian languages.")
    }

    private var setupSteps: some View {
        PageSection(name: L("Finish setup")) {
            if !model.hasKey {
                step(L("Add your Sarvam API key"), L("Vox uses it to understand you."), button: L("Add key")) { model.page = .settings }
                if model.micStatus != .authorized { Hairline() }
            }
            switch model.micStatus {
            case .authorized: EmptyView()
            case .notDetermined:
                step(L("Allow the microphone"), L("It's on only while you hold the shortcut."), button: L("Allow")) { model.askForMicrophone() }
            default:
                step(L("The microphone is blocked"), L("Turn on Vox in System Settings."), button: L("Open settings")) { model.askForMicrophone() }
            }
        }
    }

    private func step(_ title: String, _ detail: String, button: String, action: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).role(.label)
                Text(detail).role(.small).foregroundStyle(Color.quiet)
            }
            Spacer()
            Button(button, action: action).buttonStyle(.primary)
        }
        .padding(.vertical, 10)
    }

    private func runTyped() {
        let command = typed.trimmingCharacters(in: .whitespaces)
        guard !command.isEmpty, model.hasKey else { return }
        typed = ""
        model.run(command)
    }

    private struct Example: Identifiable {
        let phrase: String, result: String
        var id: String { phrase }
    }

    private var examples: some View {
        PageSection(name: L("Try saying")) {
            Rows(items: [
                Example(phrase: "YouTube pe Arijit ke gaane laga do", result: L("Opens the YouTube results")),
                Example(phrase: "Slack kholo", result: L("Opens the app")),
                Example(phrase: "Aaj ka cricket score", result: L("Searches the web")),
                Example(phrase: "Recursion kya hota hai?", result: L("Answers right away")),
                Example(phrase: "Baad mein yaad dilana, book tickets", result: L("Saves it to Later")),
            ]) { example in
                HStack(alignment: .firstTextBaseline) {
                    Text(example.phrase).role(.label)
                    Spacer()
                    Text(example.result).role(.small).foregroundStyle(Color.quiet)
                }
                .padding(.vertical, 8)
            }
        }
    }

    private var recent: some View {
        PageSection(name: L("Recent")) {
            Rows(items: Array(model.library.history.prefix(5))) { item in
                HistoryRow(item: item, read: { model.reading = item }) { model.run(item.command) }
            }
            Hairline()
            Button(L("Show all history")) { model.page = .history }.buttonStyle(.quiet).padding(.top, 8)
        }
    }
}
