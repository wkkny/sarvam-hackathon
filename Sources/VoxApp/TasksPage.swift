import SwiftUI
import VoxCore

struct TasksPage: View {
    let model: AppModel

    var body: some View {
        let running = model.tasks.filter(\.isActive).sorted { $0.started > $1.started }
        let finished = model.tasks.filter { !$0.isActive }.sorted { ($0.ended ?? $0.started) > ($1.ended ?? $1.started) }
        PageLayout(title: L("Tasks")) {
            if model.tasks.isEmpty { EmptyNote(title: L("No tasks yet"), detail: L("Say “Claude se bolo login ka bug theek kare” to give an agent some work.")) }
            if !running.isEmpty { PageSection(name: L("Running")) { rows(running) } }
            if !finished.isEmpty { PageSection(name: L("Finished")) { rows(finished) } }
        }
    }

    private func rows(_ tasks: [AgentTask]) -> some View {
        Rows(items: tasks) { task in TaskLine(task: task, stop: { model.pill.onStopTask(task.id) }) { model.openTask = task.id } }
    }
}

private struct TaskLine: View {
    let task: AgentTask
    let stop: () -> Void
    let open: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button(action: open) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    AgentMark(agent: task.agent).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.request).role(.label).lineLimit(2).underline(isHovered, color: .edge)
                        HStack(spacing: 0) {
                            Text(task.place).lineLimit(1).truncationMode(.middle)
                            Text(" · ")
                            Text(task.status).lineLimit(1).foregroundStyle(task.failure != nil ? Color.danger : task.question != nil ? .accent : .quiet).layoutPriority(1)
                        }
                        .role(.small).foregroundStyle(Color.quiet)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel([task.request, task.agent.title, task.project?.name, task.status].compactMap(\.self).joined(separator: ", "))
            if task.isActive { Button(L("Stop"), action: stop).buttonStyle(.quiet) }
            HStack(spacing: 0) {
                TaskTime(task: task).frame(width: 60, alignment: .trailing)
                Group {
                    let date = task.ended ?? task.started
                    if Calendar.current.isDateInToday(date) { Text(date, format: .dateTime.hour().minute()) } else { Text(date, format: .dateTime.day().month(.abbreviated)) }
                }
                .frame(width: 76, alignment: .trailing)
            }
            .role(.data).lineLimit(1).foregroundStyle(Color.quiet)
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
        .onTapGesture(perform: open)
        .onHover { isHovered = $0 }
    }
}

/// How long it took, or how long it has been running.
private struct TaskTime: View {
    let task: AgentTask

    var body: some View {
        if let ended = task.ended {
            let time = Duration.seconds(max(0, ended.timeIntervalSince(task.started)))
            Text(time.formatted(.time(pattern: time < .seconds(3600) ? .minuteSecond : .hourMinuteSecond)))
        } else {
            Text(task.started, style: .timer).monospacedDigit()
        }
    }
}

/// Everything about one task, in place of the list.
struct TaskPage: View {
    let model: AppModel
    let task: AgentTask
    @State private var next = ""
    @State private var problem: String?
    /// When the question now shown appeared.
    @State private var asked = Date.now

    private struct Line<Value>: Identifiable { let id: Int, value: Value }
    private func lines<Value>(_ values: [Value]) -> [Line<Value>] { values.enumerated().map { .init(id: $0, value: $1) } }

    var body: some View {
        PageLayout(title: L("Tasks")) {
            VStack(alignment: .leading, spacing: 16) {
                Button { model.openTask = nil } label: { Label(L("Back"), systemImage: "chevron.left") }.buttonStyle(.quiet)
                Text(task.request).role(.heading).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                HStack(spacing: 10) {
                    AgentMark(agent: task.agent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.project.map { "\(task.agent.title) · \($0.name)" } ?? task.agent.title).role(.label).lineLimit(1).truncationMode(.middle)
                        facts
                    }
                    Spacer(minLength: 0)
                    if task.isActive {
                        Button(L("Stop")) { model.pill.onStopTask(task.id) }.buttonStyle(.secondary)
                    } else if task.canContinue {
                        Button(L("Open in Terminal"), action: openInTerminal).buttonStyle(.secondary)
                    }
                }
                if let problem { Text(problem).role(.small).foregroundStyle(Color.danger) }
                if task.canContinue {
                    HStack(spacing: 8) {
                        VoxField(prompt: L("What next?"), text: $next).onSubmit(goOn)
                        Button(L("Continue"), action: goOn).buttonStyle(VoxButton(kind: .primary, height: 36)).disabled(!canGoOn)
                    }
                }
            }
            if let question = task.question { ask(question) }
            if let result = task.result { MarkdownText(text: result) }
            if !task.answered.isEmpty {
                PageSection(name: L("Questions")) {
                    Rows(items: lines(task.answered)) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Text(line.value.request.subject).role(.data).lineSpacing(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                            Spacer(minLength: 0)
                            Text(line.value.allowed ? L("Allowed") : L("Not allowed")).role(.small).foregroundStyle(Color.quiet).fixedSize()
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
            if !task.changedFiles.isEmpty {
                PageSection(name: L("Changed files")) {
                    Rows(items: lines(task.changedFiles)) { line in
                        Text(inProject(line.value)).role(.data).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).padding(.vertical, 8)
                    }
                }
            }
        }
    }

    private var facts: some View {
        HStack(spacing: 0) {
            Text(task.status).foregroundStyle(task.failure != nil ? Color.danger : task.question != nil ? .accent : .quiet).lineLimit(task.failure == nil ? 1 : 3)
            Text(" · ")
            TaskTime(task: task).fixedSize()
            if let tokens = task.tokens {
                Text(" · " + L("%@ tokens", (tokens.input + tokens.output).formatted(.number.notation(.compactName).locale(.init(identifier: "en_US"))))).fixedSize()
            }
        }
        .role(.small).foregroundStyle(Color.quiet)
    }

    /// The same question as in the pill, for when something else covers it there.
    private func ask(_ question: PermissionRequest) -> some View {
        PageSection(name: question.title) {
            VStack(alignment: .leading, spacing: 12) {
                Text(question.subject).font(Typeface.mono.font(12)).lineSpacing(3).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Color.wash, in: .rect(cornerRadius: 6))
                if let reason = question.reason, !reason.isEmpty { Text(reason).role(.small).foregroundStyle(Color.quiet) }
                HStack(spacing: 8) {
                    Button(L("Allow")) {
                        // The second click of a double-click could answer the next question, which nobody has read.
                        if Date.now.timeIntervalSince(asked) > 0.5 { model.pill.onAnswerPermission(task.id, question, true) }
                    }.buttonStyle(.primary)
                    Button(L("Don't allow")) { model.pill.onAnswerPermission(task.id, question, false) }.buttonStyle(.secondary)
                }
            }
        }
        .onAppear { asked = .now }
        .id(question.id)
    }

    private var words: String { next.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A finished task needs something new to do. One that was cut short can carry on without a word.
    private var canGoOn: Bool { !words.isEmpty || task.state != .finished(.done) }

    private func goOn() {
        guard canGoOn else { return }
        model.onContinueTask(task.id, words.isEmpty ? "Continue" : words)
        next = ""
    }

    private func openInTerminal() {
        Task { problem = await TerminalSession.open(task) ? nil : L("Couldn't open %@", task.agent.title) }
    }

    private func inProject(_ path: String) -> String {
        guard let folder = task.project?.folder.path, path.hasPrefix(folder + "/") else { return path }
        return String(path.dropFirst(folder.count + 1))
    }
}
