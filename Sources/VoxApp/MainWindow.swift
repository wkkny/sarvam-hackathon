import AVFoundation
import SwiftUI
import VoxCore

/// What the window's pages share.
@Observable
final class AppModel {
    enum Page: String, CaseIterable, Identifiable {
        case home, tasks, history, later, words, settings
        var id: Self { self }
        var title: String {
            switch self {
            case .home: L("Home")
            case .tasks: L("Tasks")
            case .history: L("History")
            case .later: L("Later")
            case .words: L("Words")
            case .settings: L("Settings")
            }
        }
        var icon: String {
            switch self {
            case .home: "house"
            case .tasks: "terminal"
            case .history: "clock"
            case .later: "bookmark"
            case .words: "character.book.closed"
            case .settings: "gearshape"
            }
        }
    }

    var page = Page.home { didSet { (reading, openTask) = (nil, nil) } }
    /// A message from an agent, open in place of the page.
    var reading: HistoryItem?
    /// A task, open in place of the Tasks list.
    var openTask: AgentTask.ID?
    /// Settings should scroll to Projects when it next appears.
    var goesToProjects = false
    var hasKey: Bool
    var hasElevenLabsKey = KeyStore.elevenLabs.load() != nil
    var micStatus: AVAuthorizationStatus
    /// macOS also reacts to fn. Checked again whenever the window is opened or comes to the front.
    var macOSUsesFn = FnKey.isUsedByMacOS
    let library: Library
    let setup: ShortcutSetup
    let dictation: ShortcutSetup
    let pill: PillModel
    let projects: ProjectStore
    @ObservationIgnored var run: (String) -> Void = { _ in }
    /// Continues a finished task with these words.
    @ObservationIgnored var onContinueTask: (AgentTask.ID, String) -> Void = { _, _ in }
    /// Forgets finished tasks, along with history.
    @ObservationIgnored var onClearTasks: () -> Void = {}
    @ObservationIgnored var onKeyChange: () -> Void = {}
    @ObservationIgnored var askForMicrophone: () -> Void = {}

    init(library: Library, setup: ShortcutSetup, dictation: ShortcutSetup, pill: PillModel, hasKey: Bool, micStatus: AVAuthorizationStatus, projects: ProjectStore = .init()) {
        self.library = library
        self.setup = setup
        self.dictation = dictation
        setup.other = dictation
        dictation.other = setup
        self.pill = pill
        self.projects = projects
        self.hasKey = hasKey
        self.micStatus = micStatus
    }

    var tasks: [AgentTask] {
        get { pill.tasks }
        set { pill.tasks = newValue }
    }

    func show(task: AgentTask.ID) {
        page = .tasks
        openTask = task
    }

    func showProjects() {
        page = .settings
        goesToProjects = true
    }

    /// Only fn alone is a problem. With another key, macOS leaves it to Vox.
    var warnsAboutFn: Bool {
        macOSUsesFn && [setup, dictation].contains { $0.isOn && $0.shortcut == .modifiers([.fn]) }
    }

    var isRecording: Bool {
        switch pill.state {
        case .listening, .live: !pill.isWorking
        default: false
        }
    }
}

final class MainWindow: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) { self.model = model }

    func show(_ page: AppModel.Page? = nil) {
        if let page { model.page = page }
        if window == nil {
            let window = Self.make(model)
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("main")
            self.window = window
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    static func make(_ model: AppModel) -> NSWindow {
        let host = NSHostingController(rootView: MainView(model: model))
        host.sceneBridgingOptions = []
        // SwiftUI owns the window's size limits and clears any set on the window itself. See MainView's frame.
        host.sizingOptions = [.minSize, .maxSize]
        host.safeAreaRegions = []
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = "Vox"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // Empty, only to centre the window buttons in the space above the sidebar.
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = .canvas
        window.isReleasedWhenClosed = false
        window.setContentSize(.init(width: 860, height: 600))
        // The green button grows the window to its largest size instead of filling the screen.
        window.collectionBehavior = [.fullScreenNone]
        return window
    }

    // Leaving partway through keeps the old shortcut working.
    func windowWillClose(_ notification: Notification) { for setup in [model.setup, model.dictation] { setup.cancel() } }
    func windowDidResignKey(_ notification: Notification) { for setup in [model.setup, model.dictation] where setup.step == .recording { setup.cancel() } }
    func windowDidBecomeKey(_ notification: Notification) {
        model.micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        model.macOSUsesFn = FnKey.isUsedByMacOS
    }
}

struct MainView: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Color.hairline).frame(width: 1)
            Group {
                if let item = model.reading { MessagePage(model: model, item: item) } else if let task = model.tasks.first(where: { $0.id == model.openTask }) { TaskPage(model: model, task: task).id(task.id) } else { switch model.page {
                case .home: HomePage(model: model)
                case .tasks: TasksPage(model: model)
                case .history: HistoryPage(model: model)
                case .later: LaterPage(model: model)
                case .words: WordsPage(library: model.library)
                case .settings: SettingsPage(model: model)
                } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .font(TextRole.body.font)
        .environment(\.locale, Localizer.shared.locale)
        .foregroundStyle(Color.ink)
        .tint(.accent)
        .frame(minWidth: 720, maxWidth: 960, minHeight: 480, maxHeight: 720)
        .background(Color.canvas)
    }

    private var sidebar: some View {
        VStack(spacing: 2) {
            ForEach(Array(AppModel.Page.allCases.enumerated()), id: \.element) { index, page in
                SidebarRow(title: page.title, icon: page.icon, count: page == .later ? model.library.later.count : page == .tasks ? model.tasks.count(where: \.isActive) : 0, isSelected: model.page == page) { model.page = page }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
            Spacer(minLength: 0)
        }
        // Leaves room for the window buttons.
        .padding(.top, 48).padding(.horizontal, 8)
        .frame(width: 152)
        .background(Color.sidebar)
    }
}

private struct SidebarRow: View {
    let title: String
    let icon: String
    let count: Int
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Icon(name: icon).foregroundStyle(isSelected ? Color.accent : isHovered ? .ink : .quiet)
                Text(title).font(Typeface.sans.font(14, weight: isSelected ? 500 : 400))
                    .foregroundStyle(isSelected || isHovered ? Color.ink : .quiet)
                Spacer(minLength: 0)
                if count > 0 { Text("\(count)").font(Typeface.sans.font(13)).foregroundStyle(Color.quiet) }
            }
            .padding(.horizontal, 8).frame(height: 28)
            .background(isSelected ? Color.wash : .clear, in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
