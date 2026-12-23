import SwiftUI

struct HomePage: View {
    let model: AppModel
    @State private var typed = ""

    var body: some View {
        PageLayout {
            statement
            if !model.hasKey || model.micStatus != .authorized { setupSteps }
            PageSection(name: "Type instead") {
                HStack(spacing: 8) {
                    VoxField(prompt: "Slack kholo", text: $typed, icon: "chevron.right").onSubmit(runTyped)
                    Button("Run", action: runTyped).buttonStyle(VoxButton(kind: .primary, height: 36))
                        .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty || !model.hasKey)
                }
            }
            if model.library.history.isEmpty { examples } else { recent }
        }
    }

    /// Says how to start, then becomes the user's words while they speak.
    private var statement: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(headline).role(.statement).lineLimit(2).minimumScaleFactor(0.55)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .bottomLeading)
            Text(detail).font(Typeface.sans.font(14)).foregroundStyle(Color.quiet)
        }
        .accessibilityElement(children: .combine)
    }

    private var headline: String {
        switch model.pill.state {
        case .listening: "Listening"
        case .live(let text): text
        case .result(let title, _): title
        default: "Hold \(model.setup.shortcut.description) and speak"
        }
    }

    private var detail: String {
        if model.isRecording { return "Let go when you're done." }
        if let wait = model.library.usualWait {
            return "Works in any app. Usually done \(wait.formatted(.number.precision(.fractionLength(2)))) seconds after you let go."
        }
        return "Works in any app, in Hindi, English and other Indian languages."
    }

    private var setupSteps: some View {
        PageSection(name: "Finish setup") {
            if !model.hasKey {
                step("Add your Sarvam API key", "Vox uses it to understand you.", button: "Add key") { model.page = .settings }
                if model.micStatus != .authorized { Hairline() }
            }
            switch model.micStatus {
            case .authorized: EmptyView()
            case .notDetermined:
                step("Allow the microphone", "It's on only while you hold the shortcut.", button: "Allow") { model.askForMicrophone() }
            default:
                step("The microphone is blocked", "Turn on Vox in System Settings.", button: "Open settings") { model.askForMicrophone() }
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
        PageSection(name: "Try saying") {
            Rows(items: [
                Example(phrase: "YouTube pe Arijit ke gaane laga do", result: "Opens the YouTube results"),
                Example(phrase: "Slack kholo", result: "Opens the app"),
                Example(phrase: "Aaj ka cricket score", result: "Searches the web"),
                Example(phrase: "Recursion kya hota hai?", result: "Answers right away"),
                Example(phrase: "Baad mein yaad dilana, book tickets", result: "Saves it to Later"),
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
        PageSection(name: "Recent") {
            Rows(items: Array(model.library.history.prefix(5))) { item in
                HistoryRow(item: item) { model.run(item.command) }
            }
            Hairline()
            Button("Show all history") { model.page = .history }.buttonStyle(.quiet).padding(.top, 8)
        }
    }
}
