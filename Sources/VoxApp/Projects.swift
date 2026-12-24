import SwiftUI
import VoxCore

/// The folders the user lets agents work in.
@Observable
final class ProjectStore {
    private static let key = "projects"
    private let isSaved: Bool
    private(set) var projects: [Project] = [] {
        didSet { if isSaved { UserDefaults.standard.set(projects.map(\.folder.path), forKey: Self.key) } }
    }

    /// Pass false to keep everything in memory, for snapshots.
    init(isSaved: Bool = true) {
        self.isSaved = isSaved
        if isSaved { projects = (UserDefaults.standard.stringArray(forKey: Self.key) ?? []).map { Project(folder: URL(filePath: $0, directoryHint: .isDirectory)) } }
    }

    func add(_ found: [Project]) {
        projects = (projects + found.filter { new in !projects.contains { $0.id == new.id } }).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func remove(_ project: Project) { projects.removeAll { $0.id == project.id } }

    /// The folder itself, or each Git repository directly inside it if it is not one but holds some.
    static func find(in folder: URL) -> [Project] {
        let repositories = ProjectIndex.projects(in: folder)
        return repositories.isEmpty ? [Project(folder: folder)] : repositories
    }
}

struct ProjectRows: View {
    let store: ProjectStore

    var body: some View {
        ControlRow(name: L("Projects"), detail: L("Folders agents may work in.")) {
            Button(L("Add folder"), action: add).buttonStyle(.secondary)
        } below: {
            Rows(items: store.projects) { project in
                HStack(spacing: 16) {
                    Text(project.name).role(.label).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                    Text((project.folder.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath).role(.small).foregroundStyle(Color.quiet)
                        .lineLimit(1).truncationMode(.middle).frame(minWidth: 80, maxWidth: .infinity, alignment: .leading)
                    Button(L("Remove %@", project.name), systemImage: "trash") { store.remove(project) }
                        .labelStyle(.iconOnly).buttonStyle(.quiet).help(L("Remove"))
                }
                .padding(.vertical, 8)
            }
        }
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = L("Add")
        panel.begin { if $0 == .OK { store.add(panel.urls.flatMap(ProjectStore.find)) } }
    }
}
