#if DEBUG
import AVFoundation
import AppKit
import VoxCore

/// Runs commands through the real app code and agents, and prints what the pill would show. Nothing appears on screen
/// except apps the commands open, and nothing is saved.
///
/// `SARVAM_API_KEY=… .build/debug/VoxApp -rehearse "Claude se bolo…|yes|kaam kahan tak pahuncha" -project <folder>`
/// While an agent asks for permission, a step is the spoken reply, or "click" for the Allow button. Otherwise "yes", "no" and "click" are skipped.
enum Rehearsal {
    static var isOn: Bool { UserDefaults.standard.string(forKey: "rehearse") != nil }

    static func start() {
        let steps = (UserDefaults.standard.string(forKey: "rehearse") ?? "").split(separator: "|").map(String.init)
        let pill = PillPanel(), projects = ProjectStore(isSaved: false), library = Library(file: nil)
        pill.alphaValue = 0
        if let folder = UserDefaults.standard.string(forKey: "project") { projects.add(ProjectStore.find(in: URL(filePath: folder))) }
        let trigger = TalkTrigger { true }
        let model = AppModel(library: library, setup: ShortcutSetup(trigger: trigger, for: .command), dictation: ShortcutSetup(trigger: trigger, for: .dictation), pill: pill.model,
                             hasKey: true, micStatus: .authorized, projects: projects)
        let controller = CommandController(trigger: trigger, pill: pill, model: model) { say("opens Settings") }
        controller.rehearse { say("speaks \($0)") }
        Task {
            watch(pill.model)
            _ = await AgentSettings.shared.decider()
            for step in steps {
                say("> \(step)")
                if case .permission(let task, let request, _) = pill.model.state {
                    if step == "click" { pill.model.onAnswerPermission(task.id, request, true) } else { controller.desk.reply(step, to: (task, request)) }
                } else if !["yes", "no", "click"].contains(step) {
                    controller.run(typed: step)
                }
                try? await Task.sleep(for: .milliseconds(300))
                await settle(pill.model, controller)
            }
            say("tasks: \(controller.desk.center.tasks.map { "\($0.agent) \($0.size) \($0.state) \($0.changedFiles) \(String(describing: $0.tokens))" })")
            await controller.desk.center.stopAll()
            await AgentSettings.shared.decider()?.stop()
            exit(0)
        }
    }

    /// Until there is a question to answer, or nothing is running.
    private static func settle(_ pill: PillModel, _ controller: CommandController) async {
        for _ in 0..<1200 {
            if case .permission = pill.state { return }
            if !pill.isWorking, !controller.desk.center.tasks.contains(where: \.isActive) { return try! await Task.sleep(for: .milliseconds(500)) }
            try? await Task.sleep(for: .milliseconds(100))
        }
        say("gave up waiting")
    }

    private static func watch(_ pill: PillModel) {
        withObservationTracking {
            let text = switch pill.state {
            case .tasks: "tasks: \(pill.shownTask?.status ?? "none")"
            case .permission(_, let request, let needsClick): "asks \(request.kind) needsClick: \(needsClick)"
            case .taskResult(let task): "result: \(task.summary ?? task.result ?? task.status)"
            case .choices(let title, let choices): "choices \(title) \(choices.map(\.title))"
            case .offer(let title, _): "offer \(title)"
            default: "\(pill.state)"
            }
            if text != last { say("pill \(text)") }
            last = text
        } onChange: { Task { @MainActor in watch(pill) } }
    }

    private static var last = ""
    private static let began = Date()
    private static func say(_ text: String) { print(String(format: "%6.2f ", Date().timeIntervalSince(began)) + text); fflush(stdout) }
}
#endif
