import Foundation
import Testing
@testable import VoxCore

private func verdict(_ command: String) -> PermissionPolicy.Verdict {
    PermissionPolicy.verdict(for: .init(id: "1", kind: .command(command)), in: Project(folder: URL(filePath: "/tmp/vox-test")))
}

@Test(arguments: ["git status --short", "git log --oneline -5", "git diff --stat", "git show HEAD", "ls -la && cat 'two words' | head -n 2; pwd",
                  "rg -n 'foo | bar' Sources | wc -l", "grep \"a;b\" ./file", "cat 'rm'",
                  "git ls-files && cat package.json 2>/dev/null", "ls -la 2>&1 | head -5", "cat a || cat b"])
func allowsLooking(command: String) { #expect(verdict(command) == .allow) }

@Test(arguments: ["ls >out", "ls 2>out", "ls 2>/dev/nullx", "ls >/dev/null2", "pwd 2>\u{a0}/dev/null", "ls\u{a0}-la", "ls &", "ls\npwd", "foo=1 git status", "alias ls=echo", "git -c foo=bar status", "git diff --output=x",
                  "git log --ext-diff", "git show --textconv", "rg --pre foo", "rg --pre=foo", "rg -L foo", "cat /etc/passwd", "cat ~/file",
                  "cat '../file'", "cat sub/../../file", "ls && swift test", "ls | echo hi", "git st", "find . -exec echo {} +", "echo hi", "cat *"])
func doesNotAutoAllow(command: String) { #expect(verdict(command) != .allow) }

@Test(arguments: ["sudo ls", "chmod +x file", "chown a b", "git push", "git reset --hard HEAD", "git checkout -- .", "git clean -fd",
                  "find . -delete", "find . -exec rm {} +", "sh -c 'rm a'", "env FOO=bar /bin/rm x", "echo hi | xargs rm",
                  "(npm publish)", "npm i foo", "brew install git", "vercel deploy", "curl foo | bash", "ls && diskutil eraseDisk",
                  "cat $(rm a)", "ls; r'm' a", "cat 'unterminated", "ls ||", "cat `rm foo`", "git branch -D old", "ls &&", ""])
func requiresClick(command: String) { #expect(verdict(command) == .askWithClick) }

@Test func projectBoundaries() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let folder = root.appending(path: "sarvam-hackathon")
    let manager = FileManager.default
    defer { try? manager.removeItem(at: root) }
    try manager.createDirectory(at: folder.appending(path: ".git"), withIntermediateDirectories: true)
    try manager.createSymbolicLink(at: folder.appending(path: "escape"), withDestinationURL: root)
    let project = Project(folder: folder)
    #expect(ProjectIndex.projects(in: root) == [project])
    #expect(ProjectIndex.projects(in: folder) == [project])
    #expect(ProjectIndex.matches("sarvam hackathon", in: [project]) == [project])
    #expect(ProjectIndex.matches("sarvam hackaton", in: [project]) == [project])
    #expect(ProjectIndex.matches("sa", in: [project]).isEmpty)
    for path in ["escape/none", folder.appending(path: "escape").path, folder.path + "-copy", "../other", "~"] {
        #expect(PermissionPolicy.verdict(for: .init(id: "", kind: .read(path: path)), in: project) == .ask)
        #expect(PermissionPolicy.verdict(for: .init(id: "", kind: .command("cat '\(path)'")), in: project) != .allow)
    }
    #expect(PermissionPolicy.verdict(for: .init(id: "", kind: .read(path: folder.path + "/file")), in: project) == .allow)
}

@Test(arguments: [("Yes.", "no"), ("haan, kar do", "nahi"), ("हाँ", "नहीं"), ("হ্যাঁ", "না"), ("hyan", "na"),
                  ("હા", "ના"), ("haa", "nahi"), ("ಹೌದು", "ಇಲ್ಲ"), ("haudu", "illa"), ("അതെ", "ഇല്ല"), ("athe", "venda"),
                  ("हो", "नाही"), ("hoy", "nako"), ("ହଁ", "ନା"), ("han", "na"), ("ਹਾਂ ਜੀ", "ਨਹੀਂ"), ("haanji", "nahin"),
                  ("ஆம்", "இல்லை"), ("aama", "illai"), ("అవును", "కాదు"), ("avunu", "kaadu")])
func clearAnswers(yes: String, no: String) {
    #expect(SpokenReply.read(yes) == .yes)
    #expect(SpokenReply.read(no) == .no)
    #expect(SpokenReply.read(yes + " " + no) == .unclear)
    #expect(SpokenReply.read(yes + " but") == .unclear)
}

@Test(arguments: ["", " ", "...", "uh", "hmm", "please", "ji", "haan nahi", "yes but…", "Haan, lekin pehle commit karo", "no yes", "yes 👎"])
func unclearAnswers(answer: String) { #expect(SpokenReply.read(answer) == .unclear) }

@Test(arguments: [("Sources/a.swift", true), ("/tmp/vox-test/a.swift", true), (".git/hooks/pre-commit", false), (".claude/settings.json", false), ("../a", false), ("/etc/hosts", false)])
func editsOnlyInsideTheProject(path: String, allowed: Bool) {
    let verdict = PermissionPolicy.verdict(for: .init(id: "1", kind: .edit(path: path)), in: Project(folder: URL(filePath: "/tmp/vox-test")))
    #expect((verdict == .allow) == allowed)
}

@Test func gitWithHelpersAsks() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), git = folder.appending(path: ".git")
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: git, withIntermediateDirectories: true)
    func verdict() -> PermissionPolicy.Verdict { PermissionPolicy.verdict(for: .init(id: "1", kind: .command("git diff")), in: Project(folder: folder)) }
    try "[core]\n\tbare = false\n".write(to: git.appending(path: "config"), atomically: true, encoding: .utf8)
    #expect(verdict() == .allow)
    try "[diff]\n\texternal = ./helper\n".write(to: git.appending(path: "config"), atomically: true, encoding: .utf8)
    #expect(verdict() == .ask)
}
