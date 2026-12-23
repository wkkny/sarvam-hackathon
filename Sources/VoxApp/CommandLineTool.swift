import Foundation

/// The `vox` command inside the app, linked into ~/.local/bin so a terminal can find it.
enum CommandLineTool {
    static let link = URL.homeDirectory.appending(path: ".local/bin/vox")
    private static let tool = Bundle.main.bundleURL.appending(path: "Contents/Helpers/vox")

    static var isInstalled: Bool { target == tool.path }

    private static var target: String? { try? FileManager.default.destinationOfSymbolicLink(atPath: link.path) }

    /// Whether the link is ours to replace: into some copy of Vox, which may have moved.
    private static var isOurs: Bool { target?.hasSuffix(".app/Contents/Helpers/vox") == true }

    /// False if something else already has the name.
    static func install() -> Bool {
        let files = FileManager.default
        guard files.isExecutableFile(atPath: tool.path) else { return false }
        if isOurs { try? files.removeItem(at: link) }
        do {
            try files.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.createSymbolicLink(at: link, withDestinationURL: tool)
            return true
        } catch { return false }
    }

    static func remove() {
        if isOurs { try? FileManager.default.removeItem(at: link) }
    }
}
