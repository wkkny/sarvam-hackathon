import Foundation

public enum ProjectIndex {
    public static func projects(in folder: URL) -> [Project] {
        func repository(_ url: URL) -> Bool {
            FileManager.default.fileExists(atPath: url.appending(path: ".git").path)
        }
        if repository(folder) { return [Project(folder: folder)] }
        let children = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey])) ?? []
        return children.filter { (try? $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false && repository($0) }
            .map(Project.init).sorted { $0.name < $1.name }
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
