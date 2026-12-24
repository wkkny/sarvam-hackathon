import SwiftUI
import VoxCore

/// The newest running task and what it is doing now. Always the same width, so new activity moves nothing.
struct TaskRow: View {
    let model: PillModel

    var body: some View {
        if let task = model.shownTask {
            let others = model.tasks.count { $0.isActive && $0.id != task.id }
            HStack(spacing: 10) {
                AgentBadge(sender: task.agent.title)
                VStack(alignment: .leading, spacing: 1) {
                    Text(task.place).font(Typeface.sans.font(15, weight: 500)).lineLimit(1).truncationMode(.middle)
                    Text(task.status).font(Typeface.sans.font(13)).foregroundStyle(Color.pillQuiet).lineLimit(1)
                        // Indian languages end with the verb, which must stay in view.
                        .truncationMode(Localizer.shared.language == .english ? .tail : .middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([task.agent.title, task.project?.name, task.status].compactMap(\.self).joined(separator: ", "))
                if others > 0 {
                    Text("+\(others)").font(Typeface.sans.font(13, weight: 500)).monospacedDigit().foregroundStyle(Color.pillQuiet)
                        .help(L("%@ more running", "\(others)")).accessibilityLabel(L("%@ more running", "\(others)"))
                }
                if task.isActive { PillIconButton(icon: "stop.fill", isBright: model.isHovered) { model.onStopTask(task.id) }.help(L("Stop")).accessibilityLabel(L("Stop")) }
            }
            .frame(width: 300).padding(.vertical, 6)
        }
    }
}

/// Something an agent may only do if the user says yes. The exact command is always there in full.
struct PermissionCard: View {
    let model: PillModel
    let task: AgentTask
    let request: PermissionRequest
    let needsClick: Bool
    @State private var shown = Date.now

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                AgentBadge(sender: task.agent.title)
                VStack(alignment: .leading, spacing: 1) {
                    Text(request.title).font(Typeface.sans.font(15, weight: 500)).lineLimit(2)
                    Text(task.project.map { "\(task.agent.title) · \($0.name)" } ?? task.agent.title).font(Typeface.sans.font(13)).foregroundStyle(Color.pillQuiet)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            .accessibilityElement(children: .combine)
            FullCommand(text: request.subject)
            if let reason = request.reason, !reason.isEmpty { Text(reason).font(Typeface.sans.font(13)).foregroundStyle(Color.pillQuiet).lineLimit(2) }
            HStack(spacing: 8) {
                Text(needsClick ? L("Click to answer") : L("Hold %@ and answer", model.shortcut)).font(Typeface.sans.font(13)).foregroundStyle(Color.pillQuiet)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button(L("Don't allow")) { model.onAnswerPermission(task.id, request, false) }.buttonStyle(CapsuleButton(isQuiet: true)).fixedSize()
                Button(L("Allow")) {
                    // The question can appear just as the user clicks something else in the pill.
                    if Date.now.timeIntervalSince(shown) > 0.5 { model.onAnswerPermission(task.id, request, true) }
                }
                .buttonStyle(CapsuleButton()).fixedSize()
            }
            .padding(.top, 2)
        }
        .frame(width: 400, alignment: .leading)
    }
}

/// Wraps and never cuts. A long one scrolls, and says so until its end is in view.
private struct FullCommand: View {
    let text: String
    private let tallest = 176.0
    @State private var height = 0.0
    @State private var hasMore = false

    var body: some View {
        ScrollView {
            Text(text).font(Typeface.mono.font(12)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("command")) } action: { frame in
                    height = min(frame.height, tallest)
                    hasMore = frame.maxY > tallest + 8
                }
        }
        .coordinateSpace(.named("command"))
        .frame(height: height)
        .overlay(alignment: .bottom) {
            if hasMore {
                HStack(spacing: 4) {
                    Text(L("Scroll for more"))
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .font(Typeface.sans.font(12, weight: 500)).frame(maxWidth: .infinity).padding(.top, 22).padding(.bottom, 6)
                .background(LinearGradient(colors: [Self.fill.opacity(0), Self.fill, Self.fill], startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .background(Self.fill).clipShape(.rect(cornerRadius: 10))
    }

    private static let fill = Color(nsColor: .init(hex: 0x242424))
}

/// How a task ended, in a sentence or two.
struct TaskResult: View {
    let model: PillModel
    let task: AgentTask

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if task.failure == nil { AgentBadge(sender: task.agent.title) } else { Badge(icon: "exclamationmark", color: .pillError) }
                Text(task.project.map { "\(task.agent.title) · \($0.name)" } ?? task.agent.title).font(Typeface.sans.font(14)).foregroundStyle(Color.pillQuiet)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(HistoryItem.Kind.agent.pillColor)
                    .opacity(model.isSpeaking ? 1 : 0).accessibilityHidden(true)
                Button(L("Open")) { model.onOpenTask(task.id) }.buttonStyle(CapsuleButton()).fixedSize()
            }
            // The rest is one click away.
            if let failure = task.failure { Text(failure.text(task.agent)).font(Typeface.sans.font(15, weight: 500)).lineSpacing(3).lineLimit(4) }
            if let words { Text(words).font(Typeface.sans.font(15)).lineSpacing(3).lineLimit(8).foregroundStyle(task.failure == nil ? .white : .pillQuiet) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 360, alignment: .leading).padding(.bottom, 2)
    }

    private var words: AttributedString? {
        if let summary = task.summary, !summary.isEmpty { return .init(summary) }
        if let result = task.result, !result.isEmpty { return MarkdownText.inline(result) }
        return switch task.state {
        case .finished(.failed): nil
        case .finished(.done): .init(L("%@ is done", task.agent.title))
        default: .init(task.status)
        }
    }
}
