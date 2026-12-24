import Foundation

/// Catches mistakes, not a sandbox. Keep the agent's own protections on.
public enum PermissionPolicy {
    public enum Verdict: Sendable { case allow, ask, askWithClick }

    public static func verdict(for request: PermissionRequest, in project: Project) -> Verdict {
        switch request.kind {
        case .read(let path): return inside(path, project) || project.isMac && isOpenFile(path) ? .allow : .ask
        case .command(let command):
            // Agents often throw away output, which changes nothing.
            let command = plainMessage(command).replacing(/(^| )([12&]?> ?\/dev\/null|2>&1)(?=$|[ ;|&])/) { String($0.output.1) }
            guard let parts = tokenize(command) else { return .askWithClick }
            if parts.allSatisfy({ looksOnly($0, project) || isPlainFact($0) }) { return .allow }
            return parts.contains(where: sensitive) ? .askWithClick : .ask
        case .edit(let path): return edits(path, project) ? .allow : .ask
        case .network, .other: return .ask
        }
    }

    /// Files in these can run code later, or loosen the agent's own rules.
    private static let guarded: Set<String> = [".git", ".claude", ".codex", ".opencode", ".husky", ".githooks", ".envrc", ".vscode"]

    private static func edits(_ path: String, _ project: Project) -> Bool {
        guard let place = place(path, project) else { return false }
        // Both as written and where a link leads. A folder above the project does not count.
        let root = project.folder.path + "/"
        let written = path.hasPrefix(root) ? String(path.dropFirst(root.count)) : path.hasPrefix("/") ? "" : path
        return !(place + "/" + written).split(separator: "/").contains { guarded.contains($0.lowercased()) }
    }

    private static func inside(_ path: String, _ project: Project) -> Bool { place(path, project) != nil }

    /// Where in the project a path leads. Nil if that is outside.
    private static func place(_ path: String, _ project: Project) -> String? {
        guard !path.isEmpty, !path.hasPrefix("~"), !path.utf8.contains(0), !path.split(separator: "/").contains("..") else { return nil }
        let root = project.folder.resolvingSymlinksInPath().path
        var url = path.hasPrefix("/") ? URL(filePath: "/") : project.folder
        for component in path.split(separator: "/") {
            url.append(path: String(component))
            // Resolving the full name alone can miss a symlink before a nonexistent leaf.
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
                guard FileManager.default.fileExists(atPath: url.path) else { return nil }
                url = url.resolvingSymlinksInPath()
            }
        }
        let resolved = url.resolvingSymlinksInPath().path
        return resolved == root ? "" : resolved.hasPrefix(root + "/") ? String(resolved.dropFirst(root.count + 1)) : nil
    }

    /// A file or folder of the user's own that is not hidden and does not look secret. Only for work on the Mac itself: in a project,
    /// anything outside it asks.
    private static func isOpen(_ path: String) -> Bool {
        let home = URL.homeDirectory.resolvingSymlinksInPath().path
        guard path == home || path.hasPrefix(home + "/"), let place = place(path, Project(folder: URL(filePath: home))) else { return false }
        let parts = place.lowercased().split(separator: "/")
        let secret = ["password", "passwd", "secret", "credential", "token", "private", "wallet", "keychain", "id_rsa", ".pem", ".key", ".p12", ".env", "recovery", "backup-code"]
        return parts.first != "library" && !parts.contains { part in part.hasPrefix(".") || secret.contains { part.contains($0) } }
    }

    /// Not a folder, because agents search those with everything hidden in them.
    private static func isOpenFile(_ path: String) -> Bool {
        var isFolder: ObjCBool = false
        return isOpen(path) && !(FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue)
    }

    /// Whole commands that only tell something about the Mac or the user's own GitHub account.
    private static let facts: Set<[String]> = Set([
        "whoami", "id", "id -un", "id -F", "date", "uptime", "hostname", "uname -a", "uname -m", "sw_vers", "sw_vers -productVersion", "df -h", "df -h /", "pmset -g batt", "vm_stat", "memory_pressure",
        "scutil --get ComputerName", "sysctl -n hw.memsize", "sysctl -n machdep.cpu.brand_string", "ipconfig getifaddr en0", "gh auth status", "gh api user",
    ].map { $0.split(separator: " ").map(String.init) })

    private static func isPlainFact(_ words: [String]) -> Bool {
        guard !words.contains(where: { $0.contains(expands) }) else { return false }
        if facts.contains(words) || words.count == 3 && words.starts(with: ["df", "-h"]) { return true }
        if words.count == 5, words.starts(with: ["gh", "api", "user"]), ["--jq", "-q"].contains(words[3]) { return true }
        if words.starts(with: ["git", "config"]), let name = words.last, ["user.name", "user.email", "github.user"].contains(name) {
            return words[2...].dropLast().allSatisfy { ["--get", "--global"].contains($0) }
        }
        // `--web` opens a browser.
        return words.count > 2 && words[0] == "gh" && ["repo", "pr", "issue", "run", "release"].contains(words[1]) && ["list", "view", "status"].contains(words[2])
            && !words.contains { $0.hasPrefix("--web") || $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.contains("w") }
    }

    private static let options: [String: Set<String>] = [
        "pwd": [], "ls": ["-l", "-a", "-la", "-al", "-lh", "-lah", "-h", "-1", "-A", "-lt"],
        "cat": ["-n", "-b"], "head": ["-n", "-c"], "tail": ["-n", "-c"], "wc": ["-l", "-w", "-c", "-m"],
        "rg": ["-n", "-i", "-l", "-c", "-F", "-v", "-w", "-g", "--glob", "--files", "--hidden", "--no-heading", "--line-number", "-S", "-t", "-m", "-A", "-B", "-C"],
        "grep": ["-n", "-i", "-l", "-c", "-F", "-E", "-v", "-w", "-r", "-m", "-A", "-B", "-C"],
        "status": ["-s", "-b", "-sb", "--short", "--branch", "--porcelain"],
        "log": ["-n", "--oneline", "--stat", "--graph", "--all", "--decorate", "--no-patch"],
        "diff": ["--stat", "--cached", "--staged", "--name-only", "--name-status", "--shortstat", "--check"],
        "ls-files": ["-m", "-o", "-c", "--others", "--exclude-standard"],
        "show": ["--stat", "--name-only", "--oneline", "--no-patch"],
    ]

    /// Git can be set up to run programs even for `git diff` and `git status`. The project can be a folder inside a repository.
    private static func runsHelpers(_ project: Project) -> Bool {
        var folder = project.folder.resolvingSymlinksInPath()
        while !FileManager.default.fileExists(atPath: folder.appending(path: ".git").path) {
            // Without a repository there are no settings, and git does nothing.
            guard folder.path != "/" else { return false }
            folder.deleteLastPathComponent()
        }
        var places = [folder.appending(path: ".git")]
        if (try? places[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true {
            // A worktree keeps its settings with the main repository.
            func line(_ file: URL) -> String? { (try? String(contentsOf: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard let link = line(places[0]), link.hasPrefix("gitdir: ") else { return true }
            let own = URL(filePath: String(link.dropFirst(8)), directoryHint: .isDirectory, relativeTo: folder)
            guard let shared = line(own.appending(path: "commondir")) else { return true }
            places = [own, URL(filePath: shared, directoryHint: .isDirectory, relativeTo: own)]
        }
        let files = places.flatMap { place in ["config", "config.worktree"].map { place.appending(path: $0) } }.filter { FileManager.default.fileExists(atPath: $0.path) }
        return files.contains { file in
            guard let text = (try? String(contentsOf: file, encoding: .utf8))?.lowercased() else { return true }
            return ["external", "textconv", "fsmonitor", "filter", "include", "pager", "command", "program", "hookspath"].contains(where: text.contains)
        }
    }

    /// Marks where the shell would put something else, which is not known here.
    private static let expands: Character = "\u{E000}"

    private static func looksOnly(_ words: [String], _ project: Project) -> Bool {
        var args = words[...]
        guard var tool = args.popFirst() else { return false }
        let git = tool == "git"
        if git {
            guard !runsHelpers(project), let subcommand = args.popFirst(), ["log", "diff", "show", "status", "ls-files"].contains(subcommand) else { return false }
            tool = subcommand
        } else if ["log", "diff", "show", "status", "ls-files"].contains(tool) { return false }
        guard let allowed = options[tool] else { return false }
        let searches = ["rg", "grep"].contains(tool)
        // What to look for, unless there is only a list of files to make. It is text, and so are the values of these options.
        var needsPattern = searches && !args.contains("--files"), isValue = false
        for arg in args {
            guard !arg.contains(expands) else { return false }
            if isValue { isValue = false; continue }
            if arg == "--" { continue }
            if arg.hasPrefix("-") {
                if ["log", "head", "tail"].contains(tool), arg.count > 1, arg.dropFirst().allSatisfy({ $0.isASCII && $0.isNumber }) { continue }
                // Short ones can be written together, as in `-rn`.
                guard allowed.contains(arg) || !arg.hasPrefix("--") && arg.count > 2 && arg.dropFirst().allSatisfy({ allowed.contains("-\($0)") }) else { return false }
                isValue = searches && ["-g", "--glob", "-t", "-m", "-A", "-B", "-C"].contains(arg)
            } else if needsPattern {
                needsPattern = false
            } else {
                guard !arg.contains("="), !arg.contains(":"), inside(arg, project) || project.isMac && !searches && isOpen(arg) else { return false }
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
        "rimraf", "rmtree", "rmsync", "unlinksync", "rmi", "dropdb", "flushall", "flushdb", "dlx", "uvx", "pipx", "binstall",
        "vc", "twine", "unpublish", "upgrade", "reinstall", "launchctl", "crontab",
    ]

    /// What each tool does that needs a click, by the word after its name. "" is the name alone.
    private static let risky: [String: Set<String>] = {
        let node: Set = ["i", "ci", "add", "un", "r", "up", "update", "create", "init", "x", "link"]
        return [
            "npm": node, "pnpm": node, "bun": node, "yarn": ["", "add", "up", "create", "init", "link"],
            "uv": ["add", "sync", "tool"], "poetry": ["add", "update", "sync"], "bundle": ["", "update", "add"], "go": ["get"],
            "brew": ["bundle", "tap", "update"], "pod": ["update"], "composer": ["update", "require"], "mise": ["use", "i", "up"], "gem": ["update"],
            "docker": ["run"], "podman": ["run"], "terraform": ["apply"], "tofu": ["apply"], "pulumi": ["up"], "helm": ["rollback"],
        ]
    }()
    /// These reach other people or a paid account, except when they only look.
    private static let remote: Set<String> = ["gh", "kubectl", "aws", "gcloud", "gsutil", "az", "fly", "flyctl", "heroku", "railway", "wrangler", "firebase"]

    private static func sensitive(_ words: [String]) -> Bool {
        let words = words.map { $0.filter { $0 != expands } }
        let lower = words.map { $0.lowercased() }, names = lower.map { ($0 as NSString).lastPathComponent }
        let tool = names[0]
        // These only read or print what follows. Writing it to a file does not get this far.
        if ["ls", "cat", "head", "tail", "wc", "echo", "grep"].contains(tool) { return false }
        if tool == "rg" { return lower.contains { $0.hasPrefix("--pre") } }
        // The rest is a command of its own, from the project's own tools.
        if words.count > 2, lower[1] == "exec", ["bundle", "pnpm"].contains(tool) || tool == "mise" && lower[2] == "--" {
            let rest = Array(words[2...].drop { $0 == "--" })
            return rest.isEmpty || sensitive(rest)
        }
        if tool == "git", let verdict = git(words) { return verdict }
        for (i, name) in names.enumerated() {
            let after = lower[(i + 1)...].filter { !$0.hasPrefix("-") }
            if let risky = risky[name], risky.contains(after.first ?? "") { return true }
            if remote.contains(name), !after.contains(where: { word in ["list", "ls", "view", "status", "diff", "checks", "logs", "get", "describe"].contains { word == $0 || word.hasPrefix($0 + "-") } }) { return true }
            // Code from the internet.
            if ["go", "deno"].contains(name), after.first == "run", after.contains(where: { $0.contains("@") || $0.contains(":") }) { return true }
            if ["docker", "docker-compose", "podman"].contains(name), after.contains("down"), lower.contains("-v") || lower.contains("--volumes") { return true }
            if ["npm", "pnpm", "yarn", "bun", "make", "just", "task", "rake"].contains(name), after.contains(where: { $0.split { !$0.isLetter }.contains("release") }) { return true }
        }
        return lower.contains(where: isDangerous)
    }

    private static func isDangerous(_ word: String) -> Bool {
        // In a path or file name, only a whole name counts: `/bin/rm`, but not `test.sh` or `docs/install.md`.
        if !word.hasPrefix("-"), word.wholeMatch(of: /[\w.\/@+-]*\/[\w.\/@+-]*|[\w-]+(\.[\w-]+)*\.[a-z0-9]{1,5}/) != nil {
            return word.split(separator: "/").contains { dangerous.contains(String($0)) || $0.hasPrefix("mkfs.") }
        }
        return word.split { !$0.isLetter && !$0.isNumber }.contains { dangerous.contains(String($0)) }
    }

    /// Nil if the usual check of each word should decide.
    private static func git(_ words: [String]) -> Bool? {
        var args = Array(words.dropFirst())
        // Options before the command, such as another folder.
        while let first = args.first, first.hasPrefix("-") { args.removeFirst(["-C", "-c"].contains(first) ? min(2, args.count) : 1) }
        guard let command = args.first else { return nil }
        func has(_ options: String...) -> Bool { args.contains { arg in options.contains(arg) } }
        /// Among short options written together, as in `-qD`.
        func hasShort(_ letters: String) -> Bool { args.contains { $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.contains(where: letters.contains) } }
        switch command {
        case "commit":
            // The message is only text.
            var rest: [String] = [], isMessage = false
            for arg in args {
                if isMessage { isMessage = false; continue }
                isMessage = ["-m", "-am", "--message"].contains(arg)
                if !arg.hasPrefix("--message=") { rest.append(arg) }
            }
            return rest.contains { isDangerous($0.lowercased()) }
        case "checkout" where args.count > 2 && args[1] == "-b" && !has("-f", "--force"), "switch" where !has("--force", "--discard-changes", "--force-create") && !hasShort("fC"): return false
        case "switch", "filter-branch", "filter-repo": return true
        case "stash" where has("clear"), "reflog" where has("expire"): return true
        case "branch" where hasShort("dDfMC") || has("--force"), "tag" where hasShort("df") || has("--force"), "worktree" where has("-f", "--force"): return true
        default: return args.contains("-d") || args.contains("-D") ? true : nil
        }
    }

    /// Agents write long commit messages as `-m "$(cat <<'EOF' … EOF)"`, which is only text. Anything less exact is left as it is.
    private static func plainMessage(_ command: String) -> String {
        command.replacing(/-m "\$\(cat <<'(\w+)'\n([\s\S]*?)\n\1\n\)"/) { match in
            // Text after an earlier end mark would run.
            match.output.2.split(separator: "\n", omittingEmptySubsequences: false).contains(match.output.1) ? String(match.output.0) : "-m message"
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
            guard !CharacterSet.newlines.contains(c), c.value != 0, c != "\u{E000}", c == " " || c == "\t" || !c.properties.isWhitespace else { return nil }
            if let delimiter = quote {
                if c == delimiter { quote = nil }
                else {
                    if delimiter == "\"", c == "`" { return nil }
                    if delimiter == "\"", c == "\\", let next = input.first, "\"\\$`".unicodeScalars.contains(next) {
                        word.unicodeScalars.append(input.removeFirst())
                        continue
                    }
                    if delimiter == "\"", c == "$", let next = input.first {
                        if next == "_" || next.properties.isAlphabetic {
                            guard !words.isEmpty else { return nil }
                            word.append(expands)
                        // A pattern can end in one, which is only a sign.
                        } else if !"\" |)/".unicodeScalars.contains(next) { return nil }
                    }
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
                // A pattern or variable is fine as long as the program itself is plain to see.
                if "*?[]$".unicodeScalars.contains(c) {
                    guard !words.isEmpty else { return nil }
                    if c == "$" { guard let next = input.first, next == "_" || next.properties.isAlphabetic else { return nil } }
                    word.append(expands)
                } else if c == "~" {
                    // Only the user's own home folder, as in `~/dev`.
                    if word.isEmpty {
                        guard input.first.map({ $0 == "/" || $0 == " " }) ?? true else { return nil }
                        word = URL.homeDirectory.path
                        continue
                    }
                } else {
                    guard !"<>`\\(){}!#".unicodeScalars.contains(c) else { return nil }
                }
                word.unicodeScalars.append(c)
            }
        }
        flush()
        guard quote == nil, !words.isEmpty else { return nil }
        return parts + [words]
    }
}
