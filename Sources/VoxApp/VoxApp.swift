import AVFoundation
import SwiftUI
import VoxCore

@main
struct VoxApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage(PillPosition.key) private var position = PillPosition.bottom

    var body: some Scene {
        MenuBarExtra("Vox", systemImage: "waveform") {
            Text(L("Hold %@ and speak", delegate.setup.shortcut.description))
            if delegate.dictation.isOn { Text(L("Hold %@ to dictate", delegate.dictation.shortcut.description)) }
            Divider()
            Picker(L("Pill position"), selection: $position) {
                ForEach(PillPosition.allCases) { Text($0.title).tag($0) }
            }
            Button(L("Open Vox")) { delegate.show(.home) }
            Button(L("Settings…")) { delegate.show(.settings) }
                .keyboardShortcut(",")
            Divider()
            Button(L("Quit Vox")) { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let trigger = TalkTrigger {
        FileManager.default.fileExists(atPath: Library.standardFile.path) || KeyStore.sarvam.load() != nil
    }
    private(set) lazy var setup = ShortcutSetup(trigger: trigger, for: .command)
    private(set) lazy var dictation = ShortcutSetup(trigger: trigger, for: .dictation)
    private var controller: CommandController?
    private var window: MainWindow?
    private var server: SocketServer?

    /// Early, so a hidden Dock icon does not flash up while Vox opens.
    func applicationWillFinishLaunching(_ notification: Notification) {
        DockIcon.apply()
        Look.shared.applyAppearance()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if let folder = UserDefaults.standard.string(forKey: "renderReadme") {
            DispatchQueue.main.async {
                ReadmeShots.write(to: URL(filePath: folder))
                exit(0)
            }
            return
        }
        if let folder = UserDefaults.standard.string(forKey: "renderPill") {
            // After launch has finished, so the window handles clicks as it does in the app.
            DispatchQueue.main.async {
                let folder = URL(filePath: folder)
                PillSnapshots.write(to: folder)
                PillSnapshots.writePages(to: folder)
                PillSnapshots.writeSetup(to: folder)
                exit(0)
            }
            return
        }
        if Rehearsal.isOn { return Rehearsal.start() }
        #endif
        // If Vox quit unexpectedly while the user was dictating.
        SystemSound.restore()
        let pill = PillPanel()
        let model = AppModel(library: Library(), setup: setup, dictation: dictation, pill: pill.model, hasKey: KeyStore.sarvam.load() != nil,
                             micStatus: AVCaptureDevice.authorizationStatus(for: .audio))
        let window = MainWindow(model: model)
        let controller = CommandController(trigger: trigger, pill: pill, model: model) { window.show(.settings) }
        controller.openMessage = { item in
            window.show(.history)
            model.reading = item
        }
        controller.desk.openTask = { id in
            window.show(.tasks)
            model.openTask = id
        }
        self.window = window
        self.controller = controller
        controller.start()
        server = try? SocketServer { await controller.answer($0) }
        // Opened by the user, or not set up yet. Stay out of the way when macOS opens Vox at login.
        if !model.hasKey || !Self.openedAtLogin { window.show() }
    }

    /// An agent must not go on working, or be cut off, without the user knowing.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let desk = controller?.desk, desk.center.tasks.contains(where: \.isActive) else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = L("An agent is still working")
        alert.informativeText = L("Quitting stops it. You can continue the task later.")
        alert.addButton(withTitle: L("Quit Vox"))
        alert.addButton(withTitle: L("Cancel"))
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        Task {
            await desk.center.stopAll()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        server?.stop()
        SystemSound.restoreNow()
    }

    func show(_ page: AppModel.Page) { window?.show(page) }

    /// Clicking the Dock icon, or opening Vox again, opens the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        window?.show()
        return false
    }

    /// Closing the window leaves the shortcut working.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private static var openedAtLogin: Bool {
        NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}
