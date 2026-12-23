import AppKit

/// Whether Vox shows in the Dock. The menu bar icon is always there.
enum DockIcon {
    static let key = "hidesDockIcon"

    static func apply() {
        let policy: NSApplication.ActivationPolicy = UserDefaults.standard.bool(forKey: key) ? .accessory : .regular
        guard NSApp.activationPolicy() != policy else { return }
        // macOS puts the app behind others when this changes, so bring back a window the user was looking at.
        let front = NSApp.keyWindow
        NSApp.setActivationPolicy(policy)
        guard let front else { return }
        DispatchQueue.main.async {
            NSApp.activate()
            front.makeKeyAndOrderFront(nil)
        }
    }
}
