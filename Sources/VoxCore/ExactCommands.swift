import Foundation

/// Commands Vox carries out at once, without asking any model.
///
/// Only when it knows the whole sentence. One unknown word, such as "mat" in "Slack mat kholo", and the agent decides:
/// a wrong instant action is worse than a one second wait.
public enum ExactCommands {
    /// `taskRunning`: a bare "ruk jao" or "stop" could then mean the agent's work, so it is left to the agent.
    public static func action(for transcript: String, apps: AppIndex, taskRunning: Bool = false) -> Action? {
        var words = Self.words(transcript)
        guard !words.isEmpty, words.count <= 10 else { return nil }
        // "Can you open Gmail?" asks for it. Any other question is not a command.
        if ["can", "could", "will", "would"].contains(words[0]), words.count > 3, words[1] == "you" {
            words.removeFirst(2)
            return openFirst.contains(words[0]) || fillers.contains(words[0]) ? open(words, apps, transcript) : nil
        }
        guard !transcript.contains("?") else { return nil }
        return open(words, apps, transcript) ?? media(words, taskRunning)
    }

    /// Lowercase words, spelled one way: Indian scripts have several ways to write the same letter.
    static func words(_ text: String) -> [String] {
        var scalars = String.UnicodeScalarView()
        for scalar in text.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars where scalar.properties.generalCategory != .format {
            switch scalar.value {
            case 0x093C, 0x09BC, 0x0A3C, 0x0ABC, 0x0B3C, 0x0CBC: continue  // the dot under a letter, as in ज़
            case 0x0901: scalars.append("\u{0902}")
            default: scalars.append(scalar)
            }
        }
        return String(scalars).precomposedStringWithCanonicalMapping.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// The phrases in a comma separated list, each as its words joined by a space.
    private static func phrases(_ lists: String...) -> Set<String> { Set(lists.flatMap { $0.split(separator: ",") }.map { words(String($0)).joined(separator: " ") }) }

    private static func combine(_ stems: String, _ endings: String) -> String {
        stems.split(separator: ",").flatMap { stem in endings.split(separator: ",").map { "\(stem) \($0)" } }.joined(separator: ",")
    }

    static let fillers = phrases("""
        please,plz,pls,zara,jara,yaar,yar,bhai,ok,okay,now,abhi,vox,kripya,krupya,konjam,koncham,swalpa,ektu,onnu,\
        प्लीज़,ज़रा,यार,भाई,अभी,कृपया,প্লিজ,একটু,પ્લીઝ,જરા,ਪਲੀਜ਼,ਜ਼ਰਾ,ପ୍ଲିଜ୍,ଟିକେ,ப்ளீஸ்,கொஞ்சம்,ప్లీజ్,కొంచెం,ಪ್ಲೀಸ್,ಸ್ವಲ್ಪ,പ്ലീസ്,ഒന്ന്
        """)

    // MARK: Opening an app

    // "Do it" in each language, said after an English verb: "open karo", "pause pannu".
    private static let latinDo = "karo,kar do,kar de,kar,karna,kar dena,kijiye,kariye,kar dijiye,kara,kari do,kar dio,kar deo,koro,kore dao,pannu,pannunga,cheyi,cheyyi,chey,cheyandi,madu,madi,maadu,maadi,cheyyu,cheyyuka"
    private static let hindiDo = "करो,कर दो,कर दे,कर,करना,कीजिए,करिए,कर दीजिए,करा"
    private static let bengaliDo = "করো,কর,করে দাও,করুন"
    private static let gujaratiDo = "કરો,કર,કરી દો"
    private static let punjabiDo = "ਕਰੋ,ਕਰ,ਕਰ ਦਿਓ,ਕਰ ਦੋ"
    private static let odiaDo = "କର,କରନ୍ତୁ,କରିଦିଅ"
    private static let tamilDo = "பண்ணு,பண்ணுங்க,பண்ணுங்கள்,செய்,செய்யவும்"
    private static let teluguDo = "చేయి,చెయ్యి,చెయ్,చేయండి"
    private static let kannadaDo = "ಮಾಡು,ಮಾಡಿ"
    private static let malayalamDo = "ചെയ്യുക,ചെയ്യൂ,ചെയ്യ്,ആക്കുക,ആക്കൂ"

    /// Before the name only. "Slack open" on its own could be a question.
    private static let openFirst = phrases("open,open up,launch,switch to")
    static let openWords = phrases(
        "kholo,khol,khol do,khol de,kholna,khol dena,kholiye,khol dijiye,khulo,khule dao,kholi do,khol deo,khol dio,ughad,ughada,thira,thirakkavum,teruvu,teravandi,terey,tereyiri,thurakku,thurakkuka",
        combine("open", latinDo),
        "खोलो,खोल,खोल दो,खोल दे,खोलना,खोलिए,खोलें,खोल दीजिए,उघड,उघडा", combine("ओपन", hindiDo),
        "খোলো,খোল,খুলুন,খোলুন,খুলে দাও,খুলে দিন", combine("ওপেন", bengaliDo),
        "ખોલો,ખોલ,ખોલી દો", combine("ઓપન", gujaratiDo),
        "ਖੋਲ੍ਹੋ,ਖੋਲੋ,ਖੋਲ੍ਹ ਦਿਓ,ਖੋਲ ਦਿਓ,ਖੋਲ੍ਹ ਦੋ", combine("ਓਪਨ", punjabiDo),
        "ଖୋଲ,ଖୋଲନ୍ତୁ,ଖୋଲି ଦିଅ,ଖୋଲିଦିଅ", combine("ଓପନ୍,ଓପନ", odiaDo),
        "திற,திறக்கவும்,திறங்கள்,திறந்து விடு", combine("ஓபன்,ஓப்பன்", tamilDo),
        "తెరువు,తెరవండి,తెరవు", combine("ఓపెన్", teluguDo),
        "ತೆರೆ,ತೆರೆಯಿರಿ", combine("ಓಪನ್", kannadaDo),
        "തുറക്കുക,തുറക്കൂ,തുറക്ക്", combine("ഓപ്പൺ,ഓപ്പണ്‍", malayalamDo))

    private static func open(_ words: [String], _ apps: AppIndex, _ transcript: String) -> Action? {
        let words = trimmed(words[...])
        // The longest open word first: "khol do" before "khol".
        for length in stride(from: min(3, words.count - 1), to: 0, by: -1) {
            let first = words.prefix(length).joined(separator: " "), last = words.suffix(length).joined(separator: " ")
            var name: ArraySlice<String>
            if openWords.contains(last) { name = words.dropLast(length) } else if openWords.contains(first) || openFirst.contains(first) { name = words.dropFirst(length) } else { continue }
            name = trimmed(name)
            if let app = apps.exact(name.joined()) { return .openApp(name: app.name) }
            if let first = name.first, ["the", "my", "mera", "meri", "मेरा", "मेरी"].contains(first) { name = name.dropFirst() }
            if let end = name.last, ["app", "ko", "ऐप", "को", "ஆப்"].contains(end) { name = name.dropLast() }
            if let app = apps.exact(name.joined()) { return .openApp(name: app.name) }
            return site(name, apps, transcript).map { .openSite($0) }
        }
        return nil
    }

    /// The website, if the name is one and no app could be meant.
    private static func site(_ name: ArraySlice<String>, _ apps: AppIndex, _ transcript: String) -> Site? {
        var name = name, saysSite = false
        while let end = name.last, ["website", "site", "page", "ki", "ka", "की", "का", "वेबसाइट", "साइट"].contains(end) {
            saysSite = saysSite || !["ki", "ka", "की", "का"].contains(end)
            name = name.dropLast()
        }
        // An address said in full, if it is all that was named.
        if let said = Site.said(in: transcript).first, let host = said.home.host() {
            let spoken = name.filter { !["dot", "www", "डॉट"].contains($0) }.joined()
            return spoken == words(host).filter { $0 != "www" }.joined() || Site.named(spoken) == said ? said : nil
        }
        guard saysSite || !apps.names(name.joined()) else { return nil }
        return Site.named(name.joined(separator: " "))
    }

    private static func trimmed(_ words: ArraySlice<String>) -> ArraySlice<String> {
        var words = words
        while let word = words.first, fillers.contains(word) { words = words.dropFirst() }
        while let word = words.last, fillers.contains(word) { words = words.dropLast() }
        return words
    }

    // MARK: Controlling what is playing

    /// How much a phrase says by itself.
    private enum Kind {
        /// Only ever about media: "pause", "next".
        case plain
        /// Also about a running task: "ruk jao", "resume".
        case loose
        /// Turns things off, a camera too, so not enough with "video": "video band karo".
        case off
        /// Starts things. With only a player's name it could mean opening the app: "Spotify chala do".
        case run
        /// Needs a word for music: "chalu karo".
        case object
    }

    private static let pauseLoans = [combine("pause", latinDo), combine("पॉज़,पॉज,पॉस", hindiDo), combine("পজ", bengaliDo), combine("પોઝ,પૉઝ", gujaratiDo), combine("ਪੌਜ਼,ਪਾਜ਼", punjabiDo),
                                     combine("ପଜ୍", odiaDo), combine("பாஸ்", tamilDo), combine("పాజ్", teluguDo), combine("ಪಾಸ್,ಪಾಜ್", kannadaDo), combine("പോസ്", malayalamDo)].joined(separator: ",")
    private static let stopLoans = [combine("stop", latinDo), combine("स्टॉप", hindiDo), combine("স্টপ", bengaliDo), combine("સ્ટોપ", gujaratiDo), combine("ਸਟਾਪ", punjabiDo),
                                    combine("ଷ୍ଟପ୍", odiaDo), combine("ஸ்டாப்", tamilDo), combine("స్టాప్", teluguDo), combine("ಸ್ಟಾಪ್", kannadaDo), combine("സ്റ്റോപ്പ്", malayalamDo)].joined(separator: ",")
    private static let playLoans = [combine("play", latinDo), combine("प्ले", hindiDo), combine("প্লে", bengaliDo), combine("પ્લે", gujaratiDo), combine("ਪਲੇ", punjabiDo),
                                    combine("ପ୍ଲେ", odiaDo), combine("ப்ளே,பிளே", tamilDo), combine("ప్లే", teluguDo), combine("ಪ್ಲೇ", kannadaDo), combine("പ്ലേ", malayalamDo)].joined(separator: ",")
    private static let nextLoans = [combine("next", latinDo), combine("नेक्स्ट", hindiDo), combine("நெக்ஸ்ட்", tamilDo), combine("నెక్స్ట్", teluguDo)].joined(separator: ",")

    // "Agla", "agla wala", "agla chalao".
    private static let nextWords = "agla,agle,अगला,अगले,pudhcha,pudhche,पुढचं,पुढचे,पुढील,porer,পরের,પછીનું,ਅਗਲਾ,ପରବର୍ତ୍ତୀ,adutha,அடுத்த,tarvata,తర్వాత,తర్వాతి,తదుపరి,mundina,ಮುಂದಿನ,അടുത്ത,नेक्स्ट,next"
    private static let previousWords = "pichla,pichhla,pichle,पिछला,पिछले,magcha,मागचं,मागचे,मागील,ager,আগের,પાછલું,ਪਿਛਲਾ,ପୂର୍ବବର୍ତ୍ତୀ,mundhaiya,முந்தைய,మునుపటి,hindina,ಹಿಂದಿನ,previous"
    private static let runWords = "chalao,chala do,chala de,lagao,laga do,laga de,laga,bajao,baja do,चलाओ,चला दो,लगाओ,लगा दो,बजाओ,बजा दो,लावा,চালাও,চালিয়ে দাও,ચલાવો,વગાડો,ਚਲਾਓ,ਲਾ ਦਿਓ,ਵਜਾਓ,ଚଲାଅ,ବଜାଅ,podu,போடு,போடுங்க,pettu,పెట్టు,haaku,ಹಾಕು,വെക്ക്,വയ്ക്കൂ"

    private static let media: [String: (MediaCommand, Kind)] = {
        var table: [String: (MediaCommand, Kind)] = [:]
        func add(_ command: MediaCommand, _ kind: Kind, _ lists: String...) {
            for list in lists { for phrase in phrases(list) { table[phrase] = (command, kind) } }
        }
        add(.pause, .plain, "pause,pause it,पॉज़,পজ,பாஸ்", pauseLoans)
        add(.pause, .loose, "roko,rok do,rok de,rok,ruko,ruk jao,रोको,रोक दो,रुको,रुक जाओ,থামাও,থামো,থামিয়ে দাও,thamao,રોકો,રોકી દો,ਰੋਕੋ,ਰੋਕ ਦਿਓ,thambva,थांबवा,थांबव,ରୁହ")
        add(.pause, .off, "stop,stop it,chup,chup karo,चुप", stopLoans, combine("band,bandh", latinDo), combine("बंद,बन्द", hindiDo), combine("বন্ধ", bengaliDo), "bondho koro", combine("બંધ", gujaratiDo), combine("ਬੰਦ", punjabiDo), combine("ବନ୍ଦ", odiaDo),
            "niruthu,nirutthu,niruthunga,நிறுத்து,நிறுத்துங்க,நிறுத்துங்கள்,நிறுத்தவும்,aapu,aapandi,aapeyi,ఆపు,ఆపండి,ఆపేయి,ఆపెయ్,nillisu,nillisi,ನಿಲ್ಲಿಸು,ನಿಲ್ಲಿಸಿ,nirthu,nirthuka,നിർത്തുക,നിർത്തൂ,നിർത്ത്")
        add(.pause, .object, "turn off,switch off,off karo,off kar do")
        add(.resume, .plain, "play,प्ले,প্লে,ப்ளே", playLoans)
        add(.resume, .loose, "resume,resume karo,resume kar do,continue playing,phir se chalao,phir se chala do,phir se chalu karo,wapas chalao,wapas chala do,फिर से चलाओ,फिर से चला दो,फिर से चालू करो")
        add(.resume, .run, runWords)
        add(.resume, .object, "start,start karo,chalu karo,chalu kar do,चालू करो,चालू कर दो,चालू करा,चालु करो,চালু করো,ચાલુ કરો,ਚਾਲੂ ਕਰੋ,ଚାଲୁ କର")
        for (command, stems) in [(MediaCommand.next, nextWords), (.previous, previousWords)] {
            add(command, .plain, stems, combine(stems, runWords), combine(stems, "wala,वाला,play karo,प्ले करो"), combine("play", stems))
        }
        add(.next, .plain, "skip,skip it,skip karo,skip kar do,play the next,go to next,स्किप करो", nextLoans)
        add(.previous, .plain, "play the previous,go to previous", combine("previous", latinDo))
        return table
    }()

    private static let music = phrases("""
        gaana,gana,gaane,gane,song,songs,music,track,गाना,गाने,गानों,म्यूज़िक,म्यूजिक,संगीत,सॉन्ग,गाणं,गाणे,गाणी,gaan,গান,গানটা,মিউজিক,geet,gaayan,ગીત,ગાયન,મ્યુઝિક,ਗਾਣਾ,ਗਾਣੇ,ਗੀਤ,ଗୀତ,\
        paattu,pattu,paatta,paadal,பாட்டு,பாட்டை,பாடல்,பாடலை,மியூசிக்,paata,pata,పాట,పాటను,పాటలు,మ్యూజిక్,haadu,haadannu,ಹಾಡು,ಹಾಡನ್ನು,ಮ್ಯೂಸಿಕ್,പാട്ട്,പാട്ടു,മ്യൂസിക്
        """)
    private static let video = phrases("video,वीडियो,विडियो,ভিডিও,વિડિઓ,વીડિયો,ਵੀਡੀਓ,ଭିଡିଓ,வீடியோ,வீடியோவை,వీడియో,ವಿಡಿಯೋ,വീഡിയോ")
    private static let these: Set<String> = phrases("the,this,my,yeh,ye,is,यह,ये,इस,এই,આ,ਇਹ,ଏହି,indha,intha,இந்த,ee,ఈ,ಈ,ഈ")
    private static let before: Set<String> = ["on", "in"]
    private static let after = phrases("pe,par,ka,ki,ke,ko,wala,wale,mein,पे,पर,का,की,के,को,वाला,वाले,में,ର,ଏ")

    private static func media(_ words: [String], _ taskRunning: Bool) -> Action? {
        var rest = words.filter { !fillers.contains($0) }
        var player: MediaPlayer?
        search: for length in [1, 2] where rest.count >= length {
            for start in 0...(rest.count - length) {
                let name = rest[start..<(start + length)].joined()
                guard let found = MediaPlayer(rawValue: AppIndex.spoken[name] ?? name) else { continue }
                player = found
                var end = start + length, first = start
                if end < rest.count, after.contains(rest[end]) { end += 1 } else if first > 0, before.contains(rest[first - 1]) { first -= 1 }
                rest.removeSubrange(first..<end)
                break search
            }
        }
        var isMusic = false, isVideo = false
        if let noun = rest.firstIndex(where: { music.contains($0) || video.contains($0) }) {
            isMusic = music.contains(rest[noun])
            isVideo = !isMusic
            var end = noun + 1, first = noun
            if end < rest.count, ["ko", "को"].contains(rest[end]) { end += 1 }
            if first > 0, these.contains(rest[first - 1]) { first -= 1 }
            rest.removeSubrange(first..<end)
        }
        guard let (command, kind) = media[rest.joined(separator: " ")] else { return nil }
        let bare = player == nil && !isMusic && !isVideo
        let isClear = switch kind {
        case .plain: true
        case .loose: !bare || !taskRunning
        case .off: bare ? !taskRunning : !isVideo || player != nil
        case .run: bare ? !taskRunning : isMusic || isVideo
        case .object: isMusic
        }
        return isClear ? .media(command, on: player) : nil
    }
}
