import Foundation

/// The user's code projects, found by Vox itself. Nobody has to add them.
public enum ProjectIndex {
    /// Git repositories under the home folder, the latest used first.
    ///
    /// macOS asks the user before Vox may look in Desktop, Documents and Downloads, so those come only when `everywhere`,
    /// for a project that is nowhere else.
    public static func scan(_ home: URL = .homeDirectory, everywhere: Bool = false) -> [Project] {
        var found: [(project: Project, used: Date)] = []
        func children(_ folder: URL) -> [URL] {
            let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
            return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []).filter { url in
                guard let values = try? url.resourceValues(forKeys: Set(keys)) else { return false }
                return values.isDirectory == true && values.isSymbolicLink != true && values.isPackage != true
            }
        }
        func look(in folder: URL, depth: Int) {
            for child in children(folder) where !child.lastPathComponent.hasPrefix(".") && !["node_modules", "build", "vendor"].contains(child.lastPathComponent) {
                if let used = lastUsed(child) { found.append((Project(folder: child), used)) } else if depth > 1 { look(in: child, depth: depth - 1) }
            }
        }
        let asksFirst: Set = ["Desktop", "Documents", "Downloads"], neverCode: Set = ["Library", "Applications", "Pictures", "Music", "Movies", "Public"]
        for child in children(home) {
            let name = child.lastPathComponent
            guard !neverCode.contains(name), everywhere || !asksFirst.contains(name) else { continue }
            // Some tools keep projects in a hidden folder, such as ~/.t3/projects.
            if name.hasPrefix(".") { look(in: child.appending(path: "projects"), depth: 1) }
            else if let used = lastUsed(child) { found.append((Project(folder: child), used)) } else { look(in: child, depth: 3) }
        }
        return found.sorted { $0.used > $1.used }.map(\.project)
    }

    /// Nil if it is not a repository. Git writes its index on almost every use.
    private static func lastUsed(_ folder: URL) -> Date? {
        let git = folder.appending(path: ".git")
        guard FileManager.default.fileExists(atPath: git.path) else { return nil }
        return [git.appending(path: "index"), git].lazy.compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }.first ?? .distantPast
    }

    public static func matches(_ spoken: String, in projects: [Project]) -> [Project] {
        let key = AppIndex.normalize(spoken)
        guard !key.isEmpty else { return [] }
        let keyed = projects.map { ($0, AppIndex.normalize($0.name)) }
        func pick(_ test: (String) -> Bool) -> [Project] { keyed.filter { test($0.1) }.map { $0.0 } }
        let exact = pick { $0 == key }
        guard exact.isEmpty, key.count >= 3 else { return exact }
        let prefix = pick { $0.hasPrefix(key) }
        if !prefix.isEmpty { return Array(prefix.prefix(5)) }
        let containing = pick { $0.contains(key) }
        if !containing.isEmpty { return Array(containing.prefix(5)) }
        guard key.count >= 5 else { return [] }
        return Array(pick { abs($0.count - key.count) <= 1 && AppIndex.distance($0, key) <= 1 }.prefix(5))
    }
}
