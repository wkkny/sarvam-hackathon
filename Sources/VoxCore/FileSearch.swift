import Foundation

public struct FileMatch: Codable, Equatable, Sendable {
    public let path: String
    public let type: String
    public let modified: Date

    public var url: URL { URL(fileURLWithPath: path, isDirectory: type == "folder") }
    public var name: String { Self.display(url.lastPathComponent) }

    public static func display(_ text: String) -> String {
        text.components(separatedBy: CharacterSet.controlCharacters.union(.newlines)).joined()
    }

    private static let images: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tif", "tiff", "bmp", "avif"]
    private static let video: Set<String> = ["mov", "mp4", "m4v", "avi", "mkv", "webm", "mpeg"]
    static let audio: Set<String> = ["mp3", "wav", "m4a", "aac", "flac", "aiff", "ogg"]
    private static let documents: Set<String> = ["pdf", "txt", "rtf", "md", "csv", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "odt", "ods", "odp"]

    var isOpenable: Bool { [Self.documents, Self.images, Self.audio, Self.video].contains { $0.contains(type) } }

    static func types(_ type: String) -> Set<String> {
        switch type {
        case "photo", "picture", "image", "images", "photos", "screenshot": images
        case "video", "movie": video
        case "audio", "music", "song", "recording", "recordings": audio
        case "word", "worddocument", "microsoftword": ["doc", "docx"]
        case "presentation", "powerpoint", "slides": ["ppt", "pptx", "key", "odp"]
        case "spreadsheet", "excel": ["xls", "xlsx", "numbers", "csv", "ods"]
        case "document": documents
        case "text": ["txt", "md", "rtf"]
        case "directory": ["folder"]
        case "any", "file", "": []
        default: [type]
        }
    }

    // Resolve again when a choice is made. A link might have changed since the search.
    public func destination() -> (url: URL, open: Bool) {
        var target = url
        for _ in 0..<12 {
            target = target.resolvingSymlinksInPath()
            guard let values = try? target.resourceValues(forKeys: [.isAliasFileKey, .isRegularFileKey, .isSymbolicLinkKey]),
                  values.isSymbolicLink == false else { break }
            if values.isAliasFile == true {
                guard let next = try? URL(resolvingAliasFileAt: target, options: [.withoutUI, .withoutMounting]) else { break }
                target = next
                continue
            }
            let ext = target.pathExtension.lowercased()
            guard values.isRegularFile == true, values.isAliasFile == false,
                  Self.documents.contains(ext) || Self.images.contains(ext) || Self.audio.contains(ext) || Self.video.contains(ext),
                  let attrs = try? FileManager.default.attributesOfItem(atPath: target.path),
                  attrs[.type] as? FileAttributeType == .typeRegular,
                  let mode = attrs[.posixPermissions] as? Int, mode & 0o111 == 0,
                  !FileManager.default.isExecutableFile(atPath: target.path) else { return (target, false) }
            return (target, true)
        }
        return (url, false)
    }
}

public struct FileSearch: Sendable {
    public struct Result: Sendable {
        public let files: [FileMatch]
        public let finished: Bool
        public let denied: Bool
    }

    private let words: [String]
    private let sounds: [String]
    let types: Set<String>
    let day: DateInterval?
    private let screenshot: Bool
    public let terms: String

    private static let fillers: Set<String> = ["my", "the", "file", "files", "document", "wala", "vala", "wali", "vali", "mera", "meri", "mere", "ka", "ki", "open", "kholo", "phaila", "faila"]

    private static func tokens(_ text: String) -> [String] {
        let latin = text.unicodeScalars.allSatisfy { $0.isASCII } ? text : text.applyingTransform(.toLatin, reverse: false) ?? text
        return latin.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    public init(_ query: String, type: String? = nil, modified: String? = nil, now: Date = Date(), calendar: Calendar = .current) {
        terms = [query, type, modified == "any" ? nil : modified].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        // The model sometimes leaves the kind of file in the query: "budget spreadsheet", "screenshot".
        let key = type.map(AppIndex.normalize) ?? (Self.tokens(query).contains("screenshot") ? "screenshot" : "")
        types = FileMatch.types(key)
        screenshot = key == "screenshot"
                let tokens = Self.tokens(query).filter { !Self.fillers.contains($0) && (key.isEmpty || $0 != key) }
        words = tokens
        sounds = tokens.map { WordBook.sound($0).replacingOccurrences(of: "jy", with: "s") }
        let date = modified == "yesterday" ? calendar.date(byAdding: .day, value: -1, to: now) : now
        day = ["today", "yesterday"].contains(modified) ? date.flatMap { calendar.dateInterval(of: .day, for: $0) } : nil
    }

    /// True if the command says no more than this search already looks for. Then the backup model would not know better.
    func covers(_ command: String) -> Bool {
        let everyday: Set<String> = ["khol", "do", "de", "dena", "na", "dikhao", "dikha", "show", "me", "a", "please", "kal", "kala", "aaj", "aja", "yesterday", "yesterdays", "today", "todays", "s"]
        let searched = Set(words).union(Self.tokens(terms))
        return Self.tokens(command).allSatisfy { searched.contains($0) || Self.fillers.contains($0) || everyday.contains($0) }
    }

    func score(_ file: FileMatch) -> Int? {
        guard types.isEmpty || types.contains(file.type) else { return nil }
        if let day, file.modified < day.start || file.modified >= day.end { return nil }
        if words.isEmpty && !screenshot { return 0 }
        let filename = (file.path as NSString).lastPathComponent
        let name = file.type == "folder" ? filename : (filename as NSString).deletingPathExtension
        let parts = Self.tokens(name)
        if screenshot && !parts.joined().contains("screenshot") { return nil }
        var score = 0
        for (word, sound) in zip(words, sounds) {
            if parts.contains(word) { score += 4 }
            else if parts.contains(where: { $0.contains(word) }) { score += 2 }
            else if FileMatch.types(word).contains(file.type) { score += 1 }
            else if sound.count >= 4 && parts.contains(where: { part in
                guard abs(part.count - sound.count) <= 3 else { return false }
                let other = WordBook.sound(part)
                return WordBook.consonants(sound).replacingOccurrences(of: "j", with: "s") ==
                    WordBook.consonants(other).replacingOccurrences(of: "j", with: "s")
                    && AppIndex.distance(sound, other) <= 2
            }) { score += 1 }
            else { return nil }
        }
        return score + (parts.count == words.count && !words.isEmpty ? 1 : 0)
    }

    func ranked(_ files: [FileMatch]) -> [FileMatch] {
        let scored: [(score: Int, file: FileMatch)] = files.compactMap { file in score(file).map { ($0, file) } }
        let sorted = scored.sorted { ($0.score, $0.file.modified) > ($1.score, $1.file.modified) }.map(\.file)
        // A recording is rarely what someone means by "resume", so it only counts when asked for, or when nothing else matches.
        guard types.isEmpty, words.allSatisfy({ FileMatch.types($0).isDisjoint(with: FileMatch.audio) }) else { return sorted }
        let others = sorted.filter { !FileMatch.audio.contains($0.type) }
        return others.isEmpty ? sorted : others
    }
}

extension FileSearch {
    public func run(limit: Int = 5, roots: [URL]? = nil, only include: @escaping @Sendable (FileMatch) -> Bool = { _ in true }) async -> Result {
        await Task.detached(priority: .userInitiated) {
            let folders = roots ?? [FileManager.SearchPathDirectory.desktopDirectory, .documentDirectory, .downloadsDirectory]
                .flatMap { FileManager.default.urls(for: $0, in: .userDomainMask) }
            var denied = false
            let scopes = folders.filter { folder in
                guard let dir = opendir(folder.path) else {
                    if errno == EACCES || errno == EPERM { denied = true }
                    return false
                }
                closedir(dir)
                return true
            }
            guard !scopes.isEmpty else { return Result(files: [], finished: false, denied: denied) }
            return gather(scopes, limit: limit, denied: denied, only: include)
        }.value
    }

    /// Reads the folders directly. For a few hundred files that takes about 5 ms, against 150 ms or more
    /// through Spotlight, and it finds files saved a moment ago. Goes level by level, so if time runs out,
    /// only the most deeply buried files are missing.
    private func gather(_ scopes: [URL], limit: Int, denied: Bool, only include: (FileMatch) -> Bool) -> Result {
        let deadline = ContinuousClock.now + .seconds(1.5)
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isDirectoryKey, .isPackageKey]
        var folders = scopes, next = 0, found: [FileMatch] = []
        while next < folders.count, ContinuousClock.now < deadline, !Task.isCancelled {
            autoreleasepool {
                let items = try? FileManager.default.contentsOfDirectory(at: folders[next], includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
                for item in items ?? [] {
                    guard let info = try? item.resourceValues(forKeys: keys), let modified = info.contentModificationDate else { continue }
                    let isFolder = info.isDirectory == true && info.isPackage != true
                    // Thousands of files that nobody asks for by name.
                    if isFolder && item.lastPathComponent != "node_modules" { folders.append(item) }
                    let ext = item.pathExtension.lowercased()
                    found.append(FileMatch(path: item.path, type: isFolder ? "folder" : ext.isEmpty ? "unknown" : ext, modified: modified))
                }
            }
            next += 1
        }
        return Result(files: Array(ranked(found.filter(include)).prefix(limit)), finished: next == folders.count && !denied, denied: denied)
    }
}
