#if DEBUG
import SwiftUI
import VoxCore

/// Draws the README's picture of the pill with made-up data: `VoxApp -renderReadme assets`.
enum ReadmeShots {
    private static let project = Project(folder: URL(filePath: "/Users/me/Code/shop"))
    private static func ago(_ minutes: Double) -> Date { .now.addingTimeInterval(-minutes * 60) }

    private static var tasks: [AgentTask] {
        [
            .init(agent: .claude, project: project, size: .big, request: "Login ka bug theek karo aur tests chala do", state: .working, activity: .running("npm test"), started: ago(1.4)),
            .init(agent: .claude, project: project, size: .big, request: "Discount galat lag raha hai, theek karo", state: .finished(.done),
                  summary: "Discount ab sahi lag raha hai, aur saare tests pass ho gaye.", started: ago(40), ended: ago(38.2)),
        ]
    }

    static func write(to folder: URL) {
        pills(to: folder.appending(path: "pill.png"))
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
                pill(.taskResult(tasks[1]), height: 136)
            }
        }
        .padding(.vertical, 20)
        .background(LinearGradient(colors: [Color(white: 0.95), Color(white: 0.84)], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 16))
        // Not in a window: that leaves small marks at the ends of a pill.
        save(content, to: file)
    }

    private static func save(_ content: some View, to file: URL) {
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        try? NSBitmapImageRep(cgImage: image).converting(to: .sRGB, renderingIntent: .default)?.representation(using: .png, properties: [:])?.write(to: file)
    }
}
#endif
