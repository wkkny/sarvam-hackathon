import Foundation

/// Works out on the Mac which player a command names. Asking the model would change the request for every command.
extension MediaPlayer {
    private var pattern: String {
        switch self {
        case .spotify: "s[aeo]?p[aeou]+t+[iu]"
        // "youtube", "you tube", "yutyuba", "i'uti'uba", "yutiyup".
        case .youtube: "\\b(?:[yi]['ʼ’]?[ou]+|u) ?[td]+[iy]?['ʼ’ ]*[iyu]*u[bp]"
        }
    }

    /// "aur", "and", "then", "phir", Marathi "ani", Gujarati "ane", Bengali "ebam", Tamil "mattum", Telugu "mariyu".
    private static let joins = "\\b(aura?|and|then|phira?|ani|ane|ebam|marrum|mariyu|mattu)\\b|,"

    /// Where the name appears, in any script, from 0 at the start of the command to 1 at its end. In a command with
    /// joining words, each part between them gets an equal share, however long it is.
    func mentions(in command: String) -> [Double] {
        let latin = command.applyingTransform(.toLatin, reverse: false)?.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) ?? command
        var found: [Double] = [], rest = latin.startIndex..<latin.endIndex
        while let match = latin.range(of: pattern, options: [.regularExpression, .caseInsensitive], range: rest) {
            let parts = Self.parts(of: latin), part = parts.lastIndex { $0.lowerBound <= match.lowerBound } ?? 0
            let place = Double(latin.distance(from: parts[part].lowerBound, to: match.lowerBound)) / Double(max(1, latin.distance(from: parts[part].lowerBound, to: parts[part].upperBound)))
            found.append((Double(part) + place) / Double(parts.count))
            rest = match.upperBound..<latin.endIndex
        }
        return found
    }

    private static func parts(of latin: String) -> [Range<String.Index>] {
        var parts: [Range<String.Index>] = [], start = latin.startIndex
        while let join = latin.range(of: joins, options: [.regularExpression, .caseInsensitive], range: start..<latin.endIndex) {
            parts.append(start..<join.lowerBound)
            start = join.upperBound
        }
        return parts + [start..<latin.endIndex]
    }

    /// Gives each media action the player it was said with.
    ///
    /// A name used by another action does not count: "YouTube pe Kesariya chala do aur music pause karo" pauses
    /// whatever is playing, not YouTube.
    static func assign(to actions: [Action], in command: String) -> [Action] {
        let media = actions.indices.filter { if case .media = actions[$0] { true } else { false } }
        var named = allCases.flatMap { player in player.mentions(in: command).map { (player: player, place: $0) } }.sorted { $0.place < $1.place }
        guard !media.isEmpty, !named.isEmpty else { return actions }

        func use(_ player: MediaPlayer, for index: Int) {
            // The mention nearest to where the action was said.
            let place = (Double(index) + 0.5) / Double(actions.count)
            let nearest = named.indices.filter { named[$0].player == player }.min { abs(named[$0].place - place) < abs(named[$1].place - place) }
            if let nearest { named.remove(at: nearest) }
        }
        for (index, action) in actions.enumerated() {
            for player in allCases where action.uses(player) { use(player, for: index) }
        }
        // "Spotify kholo aur gaana chala do" means Spotify, unless another player is named too.
        for (index, action) in actions.enumerated() {
            guard named.count > media.count || Set(named.map(\.player)).count > 1, case .openApp(let name) = action else { continue }
            if !MediaPlayer.spotify.mentions(in: name).isEmpty { use(.spotify, for: index) }
        }
        guard !named.isEmpty else { return actions }

        var result = actions, players = [MediaPlayer?](repeating: nil, count: media.count)
        if named.count == media.count {
            players = named.map(\.player)
        } else {
            for name in named {
                let slot = media.indices.min { distance(media[$0], actions.count, name.place) < distance(media[$1], actions.count, name.place) }!
                if players[slot] == nil { players[slot] = name.player }
            }
            // "Spotify pause karo aur agla gaana" stays on Spotify.
            for slot in players.indices.dropFirst() where players[slot] == nil { players[slot] = players[slot - 1] }
        }
        for (slot, index) in media.enumerated() {
            if case .media(let command, _) = actions[index] { result[index] = .media(command, on: players[slot]) }
        }
        return result
    }

    /// How far a name is from the share of the command an action takes up.
    private static func distance(_ index: Int, _ count: Int, _ place: Double) -> Double {
        abs((Double(index) + 0.5) / Double(count) - place)
    }
}

private extension Action {
    /// Whether this action is why the player was named.
    func uses(_ player: MediaPlayer) -> Bool {
        let text: String
        switch self {
        case .playOnSpotify: return player == .spotify
        case .siteSearch(.youtube, _): return player == .youtube
        case .siteSearch(_, let query), .webSearch(let query): text = query
        case .answer(let answer, _): text = answer
        case .saveForLater(let item): text = item
        case .findFile(let query, _, _), .lookUp(let query): text = query
        case .work(let request): text = request.task
        case .askUser(let question): text = question
        case .startFocus(let goal, _): text = goal ?? ""
        case .rememberWord(let word): text = word.text
        // Opening YouTube says nothing about what is playing now. Opening Spotify does, and is handled above.
        case .openApp(let name): return player == .youtube && !player.mentions(in: name).isEmpty
        case .openSite(let site): return player == .youtube && site == .youtube
        case .media, .controlTask, .lookAtScreen: return false
        }
        return !player.mentions(in: text).isEmpty
    }
}
