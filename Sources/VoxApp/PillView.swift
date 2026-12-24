import SwiftUI
import VoxCore

/// One pill that grows and shrinks to fit what it is showing.
struct PillView: View {
    let model: PillModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: alignment) {
            Color.clear
            if model.state.kind != "hidden" {
                pill
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("panel")) } action: { model.frame = $0 }
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.6, anchor: anchor).combined(with: .opacity))
            }
        }
        .padding(PillPanel.margin)
        .coordinateSpace(.named("panel"))
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.28, dampingFraction: 0.86), value: animationKey)
        .environment(\.colorScheme, .dark)
    }

    private var animationKey: String {
        switch model.state {
        case .live(let text): "voice \(text)"
        case .listening(let isReady): "voice \(isReady)"
        case .agent: "\(model.state.kind) \(model.isExpanded)"
        default: model.state.kind
        }
    }

    private var pill: some View {
        HStack(alignment: isTall || isSummary ? .top : .center, spacing: 6) {
            content
                .id(model.state.kind)
                .transition(.opacity.animation(.easeOut(duration: 0.12)))
            if hasCloseButton { closeButton.padding(.top, isSummary ? 3 : 0) }
        }
        .padding(.leading, isTall ? 12 : isSummary ? 7 : hasBadge ? 9 : 16)
        .padding(.trailing, hasCloseButton ? 10 : 12)
        .padding(.vertical, isTall ? 12 : isSummary ? 7 : 0)
        .frame(minHeight: 44)
        .foregroundStyle(.white)
        .background(.black)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color(nsColor: .init(hex: 0x2E2E2E))))
        .shadow(color: .black.opacity(0.32), radius: 7, y: 3)
        .contentShape(shape)
        .onHover { model.isHovered = $0 }
        .gesture(DragGesture(minimumDistance: 4)
            .onChanged { _ in model.onDrag() }
            .onEnded { model.onDrop($0.predictedEndTranslation - $0.translation) })
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Vox")
    }

    private var shape: RoundedRectangle { .init(cornerRadius: 22, style: .continuous) }

    private var hasBadge: Bool {
        switch model.state {
        case .result, .notice, .offer, .failure, .tasks: true
        case .listening, .live: model.isDictating
        default: false
        }
    }

    private var isTall: Bool {
        switch model.state {
        case .choices, .answer, .agent, .permission, .taskResult: true
        default: false
        }
    }

    private var isSummary: Bool {
        if case .summary = model.state { true } else { false }
    }

    /// A permission question must not go away by accident. "Don't allow" ends it.
    private var hasCloseButton: Bool {
        if case .permission = model.state { false } else { true }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .hidden: EmptyView()
        case .listening(let isReady): voice(isReady ? model.isDictating ? L("Dictating") : L("Listening") : "", dim: true)
        case .live(let text): voice(text, dim: false)
        case .result(let kind, let title, let elapsed):
            HStack(spacing: 10) {
                Badge(icon: kind.icon, color: kind.pillColor)
                Text(title).font(Typeface.sans.font(15, weight: 500))
                if let elapsed {
                    Text("\(elapsed / .seconds(1), format: .number.precision(.fractionLength(2))) s")
                        .foregroundStyle(Color.pillQuiet).monospacedDigit()
                }
            }
            .font(Typeface.sans.font(15)).lineLimit(1).fixedSize()
        case .notice(let kind, let title, let help):
            HStack(spacing: 10) {
                Badge(icon: kind.icon, color: kind.pillColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Typeface.sans.font(15, weight: 500))
                    Text(help).font(Typeface.sans.font(13)).foregroundStyle(Color.pillQuiet).frame(maxWidth: 340, alignment: .leading)
                }
            }
            .fixedSize(horizontal: false, vertical: true).padding(.vertical, 9)
        case .summary(let lines, let elapsed): summary(lines, elapsed)
        case .answer(let text, let question):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Badge(icon: model.isSpeaking ? "speaker.wave.2.fill" : HistoryItem.Kind.answer.icon, color: HistoryItem.Kind.answer.pillColor)
                    Text(question).font(Typeface.sans.font(15, weight: 500)).lineLimit(1).truncationMode(.tail)
                }
                Text(text).font(Typeface.sans.font(15)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 340, alignment: .leading).padding(.bottom, 2)
        case .choices(let title, let choices): list(title, choices)
        case .offer(let message, let choice):
            HStack(spacing: 10) {
                if let icon = choice.icon {
                    Image(nsImage: icon).resizable().frame(width: 28, height: 28).accessibilityHidden(true)
                } else {
                    Badge(icon: HistoryItem.Kind.web.icon, color: HistoryItem.Kind.web.pillColor)
                }
                Text(message).font(Typeface.sans.font(15, weight: 500)).lineLimit(1).truncationMode(.middle)
                Button(action: choice.run) {
                    HStack(spacing: 8) {
                        Text(choice.title)
                        Text(L("Enter ↵")).foregroundStyle(.black.opacity(0.6))
                    }
                }
                .buttonStyle(CapsuleButton())
                .accessibilityLabel(choice.title)
            }
            .font(Typeface.sans.font(15)).fixedSize()
        case .agent(let message): agent(message)
        case .tasks: TaskRow(model: model)
        case .permission(let task, let request, let needsClick): PermissionCard(model: model, task: task, request: request, needsClick: needsClick)
        case .taskResult(let task): TaskResult(model: model, task: task)
        case .hint(let message): Text(message).font(Typeface.sans.font(15, weight: 500)).fixedSize()
        case .failure(let message):
            HStack(spacing: 10) {
                Badge(icon: "exclamationmark", color: .pillError)
                Text(message).font(Typeface.sans.font(15, weight: 500))
            }
            .fixedSize()
        }
    }

    /// A chip for each thing done, in the order they were said, with any answer below.
    private func summary(_ lines: [ResultLine], _ elapsed: Duration?) -> some View {
        let chips = lines.filter { $0.kind != .answer }, answers = lines.filter { $0.kind == .answer }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                if chips.isEmpty {
                    Badge(icon: model.isSpeaking ? "speaker.wave.2.fill" : HistoryItem.Kind.answer.icon, color: HistoryItem.Kind.answer.pillColor).padding(2)
                } else {
                    ChipFlow(maxWidth: 300) {
                        ForEach(Array(chips.enumerated()), id: \.offset) { Chip(line: $1) }
                    }
                }
                if !answers.isEmpty { Spacer(minLength: 0) }
                if elapsed != nil || !answers.isEmpty {
                    HStack(spacing: 8) {
                        if model.isSpeaking, !chips.isEmpty, !answers.isEmpty {
                            Image(systemName: "speaker.wave.2.fill").font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(HistoryItem.Kind.answer.pillColor).accessibilityHidden(true)
                        }
                        if let elapsed {
                            Text("\(elapsed / .seconds(1), format: .number.precision(.fractionLength(2))) s").font(Typeface.sans.font(15))
                                .foregroundStyle(Color.pillQuiet).monospacedDigit().lineLimit(1)
                        }
                    }
                    .fixedSize().frame(height: 30)
                }
            }
            ForEach(Array(answers.enumerated()), id: \.offset) { _, answer in
                Text(answer.text).font(Typeface.sans.font(15)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
            }
        }
        .frame(width: answers.isEmpty ? nil : 370, alignment: .leading).padding(.bottom, answers.isEmpty ? 0 : 6)
    }

    private func agent(_ message: AgentMessage) -> some View {
        let sender = message.sender == AgentMessage.unknownSender ? L("An agent") : message.sender
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                AgentBadge(sender: message.sender, isSpeaking: model.isSpeaking)
                Text(message.isQuestion ? L("%@ asks", sender) : sender).font(Typeface.sans.font(14)).foregroundStyle(Color.pillQuiet).lineLimit(1)
            }
            Text(message.text).font(Typeface.sans.font(15, weight: 500)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if model.isExpanded, let details = message.details {
                ScrollView { MarkdownText(text: details).padding(.trailing, 8) }.frame(height: 170)
            }
            if message.isQuestion || message.details != nil {
                HStack(spacing: 12) {
                    if message.isQuestion { Text(L("Hold %@ to reply", model.shortcut)).font(Typeface.sans.font(13)).foregroundStyle(Color.pillQuiet) }
                    Spacer(minLength: 0)
                    if message.details != nil {
                        Button(model.isExpanded ? L("Open in Vox") : L("Read more")) {
                            if model.isExpanded { model.onOpen(message) } else { model.isExpanded = true }
                        }
                        .buttonStyle(CapsuleButton())
                    }
                }
            }
        }
        .frame(width: model.isExpanded ? 420 : 340, alignment: .leading).padding(.bottom, 2)
    }

    private func voice(_ text: String, dim: Bool) -> some View {
        HStack(spacing: 11) {
            if let sender = model.replyingTo?.sender ?? model.answering?.agent.title { AgentBadge(sender: sender) }
            if model.isDictating { Badge(icon: HistoryItem.Kind.dictation.icon, color: HistoryItem.Kind.dictation.pillColor) }
            Waveform(level: model.level, isWorking: model.isWorking,
                     color: model.isDictating ? HistoryItem.Kind.dictation.pillColor : model.replyingTo == nil && model.answering == nil ? .white : HistoryItem.Kind.agent.pillColor)
            if !text.isEmpty {
                // Long commands keep their newest words in view.
                Text(text.count > 90 ? "…" + text.suffix(88).drop { $0 != " " }.dropFirst() : text).font(Typeface.sans.font(15, weight: 500))
                    .foregroundStyle(dim ? Color.pillQuiet : .white)
                    .lineLimit(2)
                    .frame(maxWidth: 380, alignment: .leading)
                    .fixedSize(horizontal: text.count < 46, vertical: true)
            }
            if let seconds = model.secondsLeft, !model.isWorking {
                Text("\(seconds)").font(Typeface.sans.font(15, weight: 500)).monospacedDigit().foregroundStyle(Color.caution)
            }
        }
        .padding(.vertical, 8)
    }

    private func list(_ title: String, _ choices: [Choice]) -> some View {
        let kind: HistoryItem.Kind = choices.first?.detail == nil ? .app : .file
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                Badge(icon: kind.icon, color: kind.pillColor)
                Text(title).font(Typeface.sans.font(15, weight: 500))
            }
            .padding(.bottom, 6)
            ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
                Button(action: choice.run) {
                    HStack(spacing: 10) {
                        Text("\(index + 1)").font(Typeface.sans.font(12, weight: 500))
                            .foregroundStyle(model.selection == index ? .black : .white)
                            .frame(width: 20, height: 20)
                            .background(model.selection == index ? HistoryItem.Kind.app.pillColor : .white.opacity(0.17), in: .rect(cornerRadius: 6))
                        if let icon = choice.icon { Image(nsImage: icon).resizable().frame(width: 20, height: 20) }
                        Text(choice.title).font(Typeface.sans.font(14, weight: 500)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 12)
                        if let detail = choice.detail { Text(detail).foregroundStyle(Color.pillQuiet).lineLimit(1).truncationMode(.middle).frame(maxWidth: 150, alignment: .trailing) }
                    }
                    .font(Typeface.sans.font(14)).padding(8)
                    .background(model.selection == index ? .white.opacity(0.12) : .clear, in: .rect(cornerRadius: 11))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .onHover { if $0 { model.selection = index } }
            }
        }
        .frame(width: 330)
    }

    private var closeButton: some View {
        PillIconButton(icon: "xmark", isBright: model.isHovered) { model.onDismiss() }
        .accessibilityLabel(L("Dismiss"))
        .help(model.state.takesEscape ? L("Dismiss (Esc)") : L("Dismiss"))
    }

    private var alignment: Alignment {
        switch model.position {
        case .bottom: .bottom
        case .top: .top
        case .left: .leading
        case .right: .trailing
        }
    }

    private var anchor: UnitPoint {
        switch model.position {
        case .bottom: .bottom
        case .top: .top
        case .left: .leading
        case .right: .trailing
        }
    }
}

private func - (a: CGSize, b: CGSize) -> CGSize { .init(width: a.width - b.width, height: a.height - b.height) }

private struct Waveform: View {
    let level: Double
    let isWorking: Bool
    var color = Color.white
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<5, id: \.self) { bar in
                    Capsule().frame(width: 3, height: height(bar, time))
                }
            }
        }
        .frame(width: 25, height: 20)
        .foregroundStyle(color.opacity(isWorking ? 0.6 : 1))
        .accessibilityHidden(true)
    }

    private func height(_ bar: Int, _ time: Double) -> Double {
        if isWorking { return 5 + 5 * (0.5 + 0.5 * sin(time * 9 - Double(bar) * 0.9)) }
        // Map speech, roughly -55 to -15 dB, onto the bars.
        let loudness = min(1, max(0, (level + 55) / 40))
        let shape = [0.55, 0.85, 1, 0.8, 0.5][bar]
        let wobble = reduceMotion ? 1 : 0.7 + 0.3 * sin(time * (11 + Double(bar) * 2.3) + Double(bar))
        return 4 + 15 * loudness * shape * wobble
    }
}

/// A small round button, brighter while the pointer is on the pill.
struct PillIconButton: View {
    let icon: String
    let isBright: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(isBright ? 0.9 : 0.5))
                .frame(width: 24, height: 24)
                .background(.white.opacity(isBright ? 0.14 : 0), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
    }
}

struct CapsuleButton: ButtonStyle {
    var isQuiet = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Typeface.sans.font(13, weight: 500)).foregroundStyle(isQuiet ? .white : .black)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.white.opacity((isQuiet ? 0.17 : 1) * (configuration.isPressed ? 0.75 : 1)), in: .capsule)
    }
}

/// The agent's app icon, or an orange dot if it has none.
struct AgentBadge: View {
    let sender: String
    var isSpeaking = false

    var body: some View {
        if let icon = AgentIcon.image(for: sender) {
            Image(nsImage: icon).resizable().frame(width: 28, height: 28).accessibilityHidden(true)
        } else {
            Badge(icon: isSpeaking ? "speaker.wave.2.fill" : HistoryItem.Kind.agent.icon, color: HistoryItem.Kind.agent.pillColor)
        }
    }
}

/// A coloured dot that shows what kind of thing happened.
struct Badge: View {
    let icon: String
    let color: Color

    var body: some View {
        Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(.black)
            .frame(width: 26, height: 26).background(color, in: .circle).accessibilityHidden(true)
    }
}

/// One thing a command did: the app's own icon or a coloured dot, and a few words.
private struct Chip: View {
    let line: ResultLine

    var body: some View {
        HStack(spacing: 6) {
            if let icon = line.icon {
                Image(nsImage: icon).resizable().frame(width: 22, height: 22)
            } else {
                Image(systemName: line.isFailure ? "exclamationmark" : line.kind.icon).font(.system(size: 10, weight: .semibold)).foregroundStyle(.black)
                    .frame(width: 20, height: 20).background(line.isFailure ? Color.pillError : line.kind.pillColor, in: .circle).padding(1)
            }
            Text(line.label ?? line.text).font(Typeface.sans.font(14, weight: 500)).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(line.isFailure ? Color(nsColor: .init(hex: 0xFFB3B5)) : .white)
        }
        .padding(.leading, 4).padding(.trailing, 11).frame(height: 30)
        .background(Color(nsColor: .init(hex: line.isFailure ? 0x3A1517 : 0x242424)), in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([line.text, line.label].compactMap(\.self).joined(separator: ", "))
    }
}

/// Puts chips side by side and starts a new row when one does not fit. Only as wide as its widest row.
private struct ChipFlow: Layout {
    let maxWidth: Double
    private let gap = 6.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        frames(subviews).reduce(CGRect.zero) { $0.union($1) }.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(subviews)) {
            view.place(at: .init(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
    }

    private func frames(_ subviews: Subviews) -> [CGRect] {
        var x = 0.0, y = 0.0
        return subviews.map { view in
            let ideal = view.sizeThatFits(.unspecified), width = min(ideal.width, maxWidth)
            if x > 0, x + width > maxWidth { (x, y) = (0, y + ideal.height + gap) }
            defer { x += width + gap }
            return .init(x: x, y: y, width: width, height: ideal.height)
        }
    }
}
