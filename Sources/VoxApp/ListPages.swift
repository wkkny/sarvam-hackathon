import SwiftUI
import VoxCore

struct HistoryRow: View {
    let item: HistoryItem
    var delete: (() -> Void)?
    var read: (() -> Void)?
    let runAgain: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Icon(name: item.kind.icon).foregroundStyle(Color.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.command).role(.label)
                Text(item.outcome).role(.small).foregroundStyle(Color.quiet).lineSpacing(2)
            }
            .textSelection(.enabled)
            Spacer(minLength: 0)
            // Always in the layout, so rows do not shift on hover.
            if item.canRunAgain {
                Button(L("Run again"), action: runAgain).buttonStyle(.quiet).opacity(isHovered ? 1 : 0)
            } else if item.kind == .dictation {
                Button(L("Copy"), action: copy).buttonStyle(.quiet).opacity(isHovered ? 1 : 0)
            } else if let read, item.details != nil {
                Button(L("Read more"), action: read).buttonStyle(.quiet)
            }
            HStack(spacing: 0) {
                Text(item.wait.map { "\((Double($0) / 1000).formatted(.number.precision(.fractionLength(2)))) s" } ?? "").frame(width: 52, alignment: .trailing)
                Text(item.date, format: .dateTime.hour().minute()).frame(width: 76, alignment: .trailing)
            }
            .role(.data).lineLimit(1).foregroundStyle(Color.quiet)
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .contextMenu {
            if item.canRunAgain { Button(L("Run again"), action: runAgain) }
            Button(L("Copy"), action: copy)
            if let delete { Button(L("Delete"), role: .destructive, action: delete) }
        }
        .accessibilityActions {
            if item.canRunAgain { Button(L("Run again"), action: runAgain) } else if item.kind == .dictation { Button(L("Copy"), action: copy) }
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.kind == .answer ? item.outcome : item.details ?? item.command, forType: .string)
    }
}

struct HistoryPage: View {
    let model: AppModel
    @State private var search = ""
    @State private var confirmsClear = false

    var body: some View {
        let days = days
        PageLayout(title: L("History")) {
            if model.library.history.isEmpty {
                EmptyNote(title: L("No commands yet"), detail: model.library.keepsHistory
                    ? L("Hold %@ and say something.", model.setup.shortcut.description) : L("History is turned off in Settings."))
            } else {
                HStack(spacing: 8) {
                    VoxField(prompt: L("Search commands and results"), text: $search, icon: "magnifyingglass")
                    Button(L("Clear history")) { confirmsClear = true }.buttonStyle(VoxButton(height: 36))
                }
                if days.isEmpty { EmptyNote(title: L("No matches"), detail: L("Nothing in your history contains “%@”.", search)) }
                ForEach(days, id: \.day) { day in
                    PageSection(name: title(day.day)) {
                        Rows(items: day.items) { item in
                            HistoryRow(item: item, delete: { model.library.removeHistory(item) }, read: { model.reading = item }) { model.run(item.command) }
                        }
                    }
                }
            }
        }
        .confirmationDialog(L("Clear all history?"), isPresented: $confirmsClear) {
            Button(L("Clear history"), role: .destructive) {
                model.library.clearHistory()
                model.onClearTasks()
            }
        } message: {
            Text(L("Finished tasks go too. Your words and Later list stay."))
        }
    }

    private var days: [(day: Date, items: [HistoryItem])] {
        let found = model.library.history.filter {
            search.isEmpty || $0.command.localizedStandardContains(search) || $0.outcome.localizedStandardContains(search)
        }
        return Dictionary(grouping: found) { Calendar.current.startOfDay(for: $0.date) }
            .map { (day: $0.key, items: $0.value) }.sorted { $0.day > $1.day }
    }

    private func title(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return L("Today") }
        if Calendar.current.isDateInYesterday(day) { return L("Yesterday") }
        return day.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(Localizer.shared.locale))
    }
}

struct LaterPage: View {
    let model: AppModel

    var body: some View {
        PageLayout(title: L("Later")) {
            if model.library.later.isEmpty {
                EmptyNote(title: L("Nothing saved"), detail: L("Say “Baad mein yaad dilana, book tickets” to save something without losing your place."))
            } else {
                Rows(items: model.library.later) { row($0) }
            }
        }
    }

    private func row(_ item: LaterItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.text).role(.label)
                Text(item.date, format: .relative(presentation: .named)).role(.small).foregroundStyle(Color.quiet)
            }
            Spacer(minLength: 0)
            Button(L("Search the web")) { NSWorkspace.shared.open(SearchURL.web(item.text)) }.buttonStyle(.quiet)
            Button(L("Done")) { model.library.finish(item) }.buttonStyle(.secondary).accessibilityLabel(L("Mark %@ as done", item.text))
        }
        .padding(.vertical, 8)
    }
}

struct WordsPage: View {
    let library: Library
    @State private var text = ""
    @State private var shortFor = ""

    private struct Suggestion: Identifiable { let id: String }

    var body: some View {
        PageLayout(title: L("Words")) {
            ControlRow(name: L("Add a word")) {
                VoxField(prompt: L("Word or name"), text: $text).onSubmit(add)
                VoxField(prompt: L("Short for (optional)"), text: $shortFor).onSubmit(add)
                Button(L("Add"), action: add).buttonStyle(VoxButton(kind: .primary, height: 36)).disabled(Word(text) == nil)
            } below: {
                Text(L("Add names Vox gets wrong, or say “Remember the word Kubernetes”. If “standup” is short for “Slack”, then “standup kholo” opens Slack."))
                    .role(.small).foregroundStyle(Color.quiet).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 560, alignment: .leading)
            }
            if !library.suggestions.isEmpty {
                PageSection(name: L("You say often")) {
                    Rows(items: library.suggestions.map(Suggestion.init)) { suggestion in
                        HStack(spacing: 16) {
                            Text(suggestion.id).role(.label)
                            Spacer(minLength: 0)
                            Button(L("Ignore")) { library.ignoreSuggestion(suggestion.id) }.buttonStyle(.quiet)
                            Button(L("Add")) { if let word = Word(suggestion.id) { library.add(word) } }.buttonStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                    }
                    Text(L("Add the ones that are spelled right.")).role(.small).foregroundStyle(Color.quiet).padding(.top, 8)
                }
            }
            if !library.words.isEmpty {
                PageSection(name: L("Your words")) {
                    Rows(items: library.words) { word in
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Text(word.text).role(.label)
                            if let shortFor = word.shortFor { Text(L("short for %@", shortFor)).role(.small).foregroundStyle(Color.quiet) }
                            Spacer(minLength: 0)
                            Button(L("Edit"), systemImage: "square.and.pencil") {
                                text = word.text
                                shortFor = word.shortFor ?? ""
                            }
                            .labelStyle(.iconOnly).buttonStyle(.quiet).help(L("Edit"))
                            Button(L("Remove %@", word.text), systemImage: "trash") { library.remove(word) }
                                .labelStyle(.iconOnly).buttonStyle(.quiet).help(L("Remove"))
                        }
                        .padding(.vertical, 8)
                    }
                    if library.words.count > Keyterms.maximumOwnWords {
                        Text(L("Vox listens hardest for the newest %@. It still corrects the rest.", "\(Keyterms.maximumOwnWords)"))
                            .role(.small).foregroundStyle(Color.quiet).padding(.top, 8)
                    }
                }
            }
        }
    }

    private func add() {
        guard let word = Word(text, shortFor: shortFor) else { return }
        library.add(word)
        text = ""
        shortFor = ""
    }
}
