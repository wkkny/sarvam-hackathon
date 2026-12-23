import AVFoundation
import SwiftUI
import VoxCore

/// What the window's pages share.
@Observable
final class AppModel {
    enum Page: String, CaseIterable, Identifiable {
        case home, history, later, words, settings
        var id: Self { self }
        var title: String {
            switch self {
            case .home: L("Home")
            case .history: L("History")
            case .later: L("Later")
            case .words: L("Words")
            case .settings: L("Settings")
            }
        }
        var icon: String {
            switch self {
            case .home: "house"
            case .history: "clock"
            case .later: "bookmark"
            case .words: "character.book.closed"
            case .settings: "gearshape"
            }
        }
    }

    var page = Page.home { didSet { reading = nil } }
    /// A message from an agent, open in place of the page.
    var reading: HistoryItem?
    var hasKey: Bool
    var micStatus: AVAuthorizationStatus
    let library: Library
    let setup: ShortcutSetup
    let pill: PillModel
    @ObservationIgnored var run: (String) -> Void = { _ in }
    @ObservationIgnored var onKeyChange: () -> Void = {}
    @ObservationIgnored var askForMicrophone: () -> Void = {}

    init(library: Library, setup: ShortcutSetup, pill: PillModel, hasKey: Bool, micStatus: AVAuthorizationStatus) {
        self.library = library
        self.setup = setup
        self.pill = pill
        self.hasKey = hasKey
        self.micStatus = micStatus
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
    func windowWillClose(_ notification: Notification) { model.setup.cancel() }
    func windowDidResignKey(_ notification: Notification) { if model.setup.step == .recording { model.setup.cancel() } }
    func windowDidBecomeKey(_ notification: Notification) { model.micStatus = AVCaptureDevice.authorizationStatus(for: .audio) }
}

struct MainView: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Color.hairline).frame(width: 1)
            Group {
                if let item = model.reading { MessagePage(model: model, item: item) } else { switch model.page {
                case .home: HomePage(model: model)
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
                SidebarRow(title: page.title, icon: page.icon, count: page == .later ? model.library.later.count : 0, isSelected: model.page == page) { model.page = page }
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
