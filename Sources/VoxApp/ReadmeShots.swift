#if DEBUG
import SwiftUI
import VoxCore

/// Draws the README's pictures with made-up data: `VoxApp -renderReadme assets`.
enum ReadmeShots {
    private static let project = Project(folder: URL(filePath: "/Users/me/Code/shop"))
    private static func ago(_ minutes: Double) -> Date { .now.addingTimeInterval(-minutes * 60) }

    private static var tasks: [AgentTask] {
        [
            .init(agent: .claude, project: project, size: .big, request: "Login ka bug theek karo aur tests chala do", state: .working, activity: .running("npm test"), started: ago(1.4)),
            .init(agent: .codex, project: Project(folder: URL(filePath: "/Users/me/Code/website")), size: .big, request: "Is branch ko review karo", state: .waiting(.init(id: "1", kind: .command("npm run build"))), started: ago(3)),
            .init(agent: .claude, project: project, size: .big, request: "Discount galat lag raha hai, theek karo", state: .finished(.done),
                  summary: "Discount ab sahi lag raha hai, aur saare tests pass ho gaye.", started: ago(40), ended: ago(38.2)),
            .init(agent: .claude, project: project, size: .small, request: "Is project mein tests kahan hain?", state: .finished(.done), started: ago(75), ended: ago(74.9)),
        ]
    }

    static func write(to folder: URL) {
        pills(to: folder.appending(path: "pill.png"))
        window(to: folder)
    }

    private static func pills(to file: URL) {
        func app(_ name: String) -> ResultLine { .opened(.init(name: name, url: URL(filePath: "/System/Applications/\(name).app"))) }
        func pill(_ state: PillState, tasks: [AgentTask] = [], height: Double) -> some View {
            let model = PillModel()
            model.shortcut = "fn"
            model.level = -22
            model.tasks = tasks
            model.state = state
            return PillView(model: model).environment(\.staticResult, true).frame(width: 440, height: height)
        }
        let paused = ResultLine(kind: .media, text: "Paused", media: .pause)
        let content = HStack(spacing: 0) {
            VStack(spacing: 0) {
                pill(.live("Notes kholo aur gaana band karo"), height: 92)
                pill(.summary([app("Notes"), paused], nil), height: 92)
                pill(.answer("Recursion ek technique hai jismein function khud ko call karta hai.", to: "Recursion kya hota hai?"), height: 136)
            }
            VStack(spacing: 0) {
                pill(.live("Claude se bolo discount ka bug theek kare"), height: 92)
                pill(.tasks, tasks: [tasks[0]], height: 92)
                pill(.taskResult(tasks[2]), height: 136)
            }
        }
        .padding(.vertical, 20)
        .background(LinearGradient(colors: [Color(white: 0.95), Color(white: 0.84)], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 16))
        // Not in a window: that leaves small marks at the ends of a pill.
        save(content, to: file)
    }

    private static func window(to folder: URL) {
        // The waits are typical of real use: about a third of a second for most commands.
        let samples: [(String, HistoryItem.Kind, String, Int, Double)] = [
            ("YouTube pe Arijit ke gaane laga do", .site, "Searched YouTube", 296, 4), ("Slack kholo", .app, "Opened Slack", 272, 11),
            ("Recursion kya hota hai?", .answer, "Recursion ek technique hai jismein function khud ko call karta hai.", 485, 26),
            ("Kal ki meeting shaam 5 baje kar dete hain, theek hai?", .dictation, L("Pasted"), 331, 33),
            ("Baad mein yaad dilana, book tickets", .later, "Saved for later", 343, 58),
        ]
        let library = Library(file: nil)
        for sample in samples.reversed() {
            library.record(.init(date: ago(sample.4), command: sample.0, kind: sample.1, outcome: sample.2, wait: sample.3))
        }
        library.saveForLater("Book tickets")
        let trigger = TalkTrigger()
        let model = AppModel(library: library, setup: ShortcutSetup(trigger: trigger, for: .command), dictation: ShortcutSetup(trigger: trigger, for: .dictation), pill: PillModel(), hasKey: true, micStatus: .authorized)
        model.tasks = tasks
        let window = MainWindow.make(model)
        window.appearance = NSAppearance(named: .darkAqua)
        window.setFrameOrigin(.init(x: -5000, y: -5000))
        window.orderFrontRegardless()
        for page in [AppModel.Page.home, .tasks] {
            model.page = page
            shoot(window.contentView?.superview, to: folder.appending(path: "\(page.rawValue).png"), radius: 12)
        }
        window.orderOut(nil)
    }

    private static func shoot(_ view: NSView?, to file: URL, radius: Double) {
        RunLoop.main.run(until: .now + 0.8)
        guard let view, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let image = rep.cgImage else { return }
        save(Image(image, scale: 2, label: Text(verbatim: "")).clipShape(.rect(cornerRadius: radius)), to: file)
    }

    private static func save(_ content: some View, to file: URL) {
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        try? NSBitmapImageRep(cgImage: image).converting(to: .sRGB, renderingIntent: .default)?.representation(using: .png, properties: [:])?.write(to: file)
    }
}
#endif
