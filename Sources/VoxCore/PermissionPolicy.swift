import Foundation

/// Catches mistakes, not a sandbox. Keep the agent's own protections on.
public enum PermissionPolicy {
    public enum Verdict: Sendable { case allow, ask, askWithClick }

    public static func verdict(for request: PermissionRequest, in project: Project) -> Verdict {
        switch request.kind {
        case .read(let path): return inside(path, project) ? .allow : .ask
        case .command(let command):
            // Agents often throw away error messages, which changes nothing.
            let command = command.replacing(/(^| )(2> ?\/dev\/null|2>&1)(?=$|[ ;|&])/) { String($0.output.1) }
            guard let parts = tokenize(command) else { return .askWithClick }
            if parts.allSatisfy({ looksOnly($0, project) }) { return .allow }
            return parts.contains(where: sensitive) ? .askWithClick : .ask
        // Files there can run code or loosen the agent's own rules, such as a git hook.
        case .edit(let path): return inside(path, project) && !path.split(separator: "/").contains { [".git", ".claude", ".codex", ".opencode"].contains($0.lowercased()) } ? .allow : .ask
        case .network, .other: return .ask
        }
    }

    private static func inside(_ path: String, _ project: Project) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("~"), !path.utf8.contains(0), !path.split(separator: "/").contains("..") else { return false }
        let root = project.folder.resolvingSymlinksInPath().path
        var url = path.hasPrefix("/") ? URL(filePath: "/") : project.folder
        for component in path.split(separator: "/") {
            url.append(path: String(component))
            // Resolving the full name alone can miss a symlink before a nonexistent leaf.
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
                guard FileManager.default.fileExists(atPath: url.path) else { return false }
                url = url.resolvingSymlinksInPath()
            }
        }
        let resolved = url.resolvingSymlinksInPath().path
        return resolved == root || resolved.hasPrefix(root + "/")
    }

    private static let options: [String: Set<String>] = [
        "pwd": [], "ls": ["-l", "-a", "-la", "-al", "-lh", "-lah", "-h", "-1", "-A", "-lt"],
        "cat": ["-n", "-b"], "head": ["-n", "-c"], "wc": ["-l", "-w", "-c", "-m"],
        "rg": ["-n", "-i", "-l", "-c", "-F", "-v", "-w", "-g", "--glob", "--files", "--hidden", "--no-heading", "--line-number"],
        "grep": ["-n", "-i", "-l", "-c", "-F", "-E", "-v", "-w"],
        "status": ["-s", "-b", "-sb", "--short", "--branch", "--porcelain"],
        "log": ["-n", "--oneline", "--stat", "--graph", "--all", "--decorate", "--no-patch"],
        "diff": ["--stat", "--cached", "--staged", "--name-only", "--name-status", "--shortstat", "--check"],
        "ls-files": ["-m", "-o", "-c", "--others", "--exclude-standard"],
        "show": ["--stat", "--name-only", "--oneline", "--no-patch"],
    ]

    /// Git can be set up to run programs even for `git diff` and `git status`.
    private static func runsHelpers(_ project: Project) -> Bool {
        let git = project.folder.appending(path: ".git")
        guard (try? git.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
            // A worktree keeps its settings elsewhere.
            return FileManager.default.fileExists(atPath: git.path)
        }
        return ["config", "config.worktree"].map { git.appending(path: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }.contains { file in
            guard let text = (try? String(contentsOf: file, encoding: .utf8))?.lowercased() else { return true }
            return ["external", "textconv", "fsmonitor", "filter", "include", "pager", "command", "program", "hookspath"].contains(where: text.contains)
        }
    }

    private static func looksOnly(_ words: [String], _ project: Project) -> Bool {
        var args = words[...]
        guard var tool = args.popFirst() else { return false }
        let git = tool == "git"
        if git {
            guard !runsHelpers(project), let subcommand = args.popFirst(), ["log", "diff", "show", "status", "ls-files"].contains(subcommand) else { return false }
            tool = subcommand
        } else if ["log", "diff", "show", "status", "ls-files"].contains(tool) { return false }
        guard let allowed = options[tool] else { return false }
        for arg in args {
            if arg == "--" { continue }
            if arg.hasPrefix("-") {
                if ["log", "head"].contains(tool), arg.count > 1, arg.dropFirst().allSatisfy({ $0.isASCII && $0.isNumber }) { continue }
                guard allowed.contains(arg) else { return false }
            } else {
                guard !arg.contains("="), !arg.contains(":"), inside(arg, project) else { return false }
            }
        }
        return true
    }

    private static let dangerous: Set<String> = [
        "rm", "rmdir", "srm", "gshred", "grm", "deldir", "unlink", "trash", "delete", "remove", "erase", "mv", "shred", "truncate", "push", "deploy",
        "publish", "install", "uninstall", "sudo", "su", "doas", "chmod", "chown", "chgrp", "chflags", "dd", "diskutil",
        "fdisk", "disktool", "disklabel", "partitiondisk", "mkfs", "mount", "umount", "hdiutil", "newfs", "clean", "reset", "checkout", "restore", "rebase",
        "revert", "drop", "prune", "destroy", "eval", "exec", "source", "sh", "bash", "zsh", "fish", "dash", "ksh",
        "curl", "wget", "unzip", "chattr", "osascript", "npx", "bunx", "vercel", "netlify", "rsync", "scp", "tee", "del", "wipefs",
    ]

    private static func sensitive(_ words: [String]) -> Bool {
        let lower = words.map { $0.lowercased() }
        if lower.contains("git") && lower.contains("-d") { return true }
        let names = Set(lower.map { ($0 as NSString).lastPathComponent })
        if !names.isDisjoint(with: ["npm", "pnpm", "bun", "yarn", "uv", "poetry"]) && !names.isDisjoint(with: ["i", "add", "ci", "yarn"]) { return true }
        return lower.contains { word in
            word.split { !$0.isLetter && !$0.isNumber }.contains { dangerous.contains(String($0)) }
        }
    }

    // Parse only a small shell grammar. Unsupported expansions and operators always require a click.
    private static func tokenize(_ command: String) -> [[String]]? {
        var parts = [[String]](), words = [String](), word = ""
        var quote: Unicode.Scalar?
        var input = command.unicodeScalars[...]
        func flush() {
            if !word.isEmpty { words.append(word); word = "" }
        }
        while let c = input.popFirst() {
            // Other kinds of space look like one, but belong to the word they are in.
            guard !CharacterSet.newlines.contains(c), c.value != 0, c == " " || c == "\t" || !c.properties.isWhitespace else { return nil }
            if let delimiter = quote {
                if c == delimiter { quote = nil }
                else {
                    if delimiter == "\"", "$`\\".unicodeScalars.contains(c) { return nil }
                    word.unicodeScalars.append(c)
                }
            } else if c == "'" || c == "\"" {
                quote = c
            } else if c == " " || c == "\t" {
                flush()
            } else if c == "|" || c == ";" || c == "&" {
                flush()
                guard !words.isEmpty else { return nil }
                if c == "&", input.popFirst() != "&" { return nil }
                if c == "|", input.first == "|" { input.removeFirst() }
                parts.append(words)
                words = []
            } else {
                guard !"<>$`\\(){}[]*?!#~".unicodeScalars.contains(c) else { return nil }
                word.unicodeScalars.append(c)
            }
        }
        flush()
        guard quote == nil, !words.isEmpty else { return nil }
        return parts + [words]
    }
}
