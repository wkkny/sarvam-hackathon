import Foundation

public struct InstalledApp: Equatable, Sendable {
    public let name: String
    public let url: URL
    public init(name: String, url: URL) { self.name = name; self.url = url }
}

/// Apps on this Mac, matched by spoken name.
public struct AppIndex: Sendable {
    public let apps: [InstalledApp]

    public init(apps: [InstalledApp]) { self.apps = apps }

    static let nicknames = [
        "chrome": "googlechrome", "vscode": "visualstudiocode", "code": "visualstudiocode",
        "word": "microsoftword", "excel": "microsoftexcel", "powerpoint": "microsoftpowerpoint",
        "teams": "microsoftteams", "zoom": "zoomus", "settings": "systemsettings",
        "systempreferences": "systemsettings", "edge": "microsoftedge", "brave": "bravebrowser",
        "calc": "calculator", "quicktime": "quicktimeplayer",
    ]

    /// Well-known names in Indian scripts, each spelled as people write it. A list, because working them out from the
    /// sound would only be a guess. Spelled as `ExactCommands.words` writes them.
    static let spoken: [String: String] = {
        let names = [
            "whatsapp": "वॉट्सऐप,वॉट्सएप,व्हाट्सएप,व्हाट्सऐप,व्हाट्सअप,वाट्सऐप,वाट्सएप,वाट्सअप,व्हॉट्सएप,व्हॉट्सऐप,व्हॉट्सॲप,হোয়াটসঅ্যাপ,হোয়াটসএপ,વોટ્સએપ,વૉટ્સએપ,વ્હોટ્સએપ,ਵਟਸਐਪ,ਵਟਸਐੱਪ,ਵ੍ਹਟਸਐਪ,ହ୍ୱାଟସଆପ୍,ହ୍ଵାଟସଆପ,வாட்ஸ்அப்,வாட்ஸ்ஆப்,வாட்சப்,వాట్సాప్,వాట్సప్,వాట్సాప్,ವಾಟ್ಸಾಪ್,ವಾಟ್ಸ್ಆಪ್,ವಾಟ್ಸಪ್,വാട്സ്ആപ്പ്,വാട്സാപ്പ്,വാട്ട്സ്ആപ്പ്",
            "slack": "स्लैक,स्लॅक,स्लेक,স্ল্যাক,સ્લેક,સ્લૅક,ਸਲੈਕ,ସ୍ଲାକ୍,ஸ்லாக்,ஸ்லேக்,స్లాక్,ಸ್ಲಾಕ್,ಸ್ಲ್ಯಾಕ್,സ്ലാക്ക്,സ്ലാക്",
            "chrome": "क्रोम,ক্রোম,ક્રોમ,ਕ੍ਰੋਮ,କ୍ରୋମ୍,குரோம்,క్రోమ్,ಕ್ರೋಮ್,ക്രോം",
            "googlechrome": "गूगल क्रोम,গুগল ক্রোম,ગૂગલ ક્રોમ,கூகுள் குரோம்,గూగుల్ క్రోమ్,ಗೂಗಲ್ ಕ್ರೋಮ್,ഗൂഗിൾ ക്രോം",
            "spotify": "स्पॉटिफाई,स्पॉटिफ़ाई,स्पोटिफाई,स्पॉटीफाई,स्पॉटिफाय,स्पॉटिफ़ाय,স্পটিফাই,સ્પોટિફાઇ,સ્પોટીફાય,સ્પોટિફાય,ਸਪੋਟੀਫਾਈ,ਸਪੌਟੀਫਾਈ,ସ୍ପଟିଫାଇ,ஸ்பாட்டிஃபை,ஸ்பாட்டிஃபை,ஸ்பாடிஃபை,స్పాటిఫై,ಸ್ಪಾಟಿಫೈ,ಸ್ಪಾಟಿಫೈ,സ്പോട്ടിഫൈ",
            "youtube": "यूट्यूब,यूटयूब,युट्यूब,यू ट्यूब,ইউটিউব,યુટ્યુબ,યૂટ્યૂબ,ਯੂਟਿਊਬ,ୟୁଟ୍ୟୁବ,ୟୁଟ୍ୟୁବ୍,யூடியூப்,யூட்யூப்,యూట్యూబ్,ಯೂಟ್ಯೂಬ್,ಯುಟ್ಯೂಬ್,യൂട്യൂബ്",
            "telegram": "टेलीग्राम,टेलिग्राम,টেলিগ্রাম,ટેલિગ્રામ,ਟੈਲੀਗ੍ਰਾਮ,ଟେଲିଗ୍ରାମ,டெலிகிராம்,టెలిగ్రామ్,ಟೆಲಿಗ್ರಾಂ,ടെലിഗ്രാം",
            "zoom": "ज़ूम,झूम,জুম,ઝૂમ,ਜ਼ੂਮ,ଜୁମ୍,ஜூம்,జూమ్,ಜೂಮ್,സൂം",
            "discord": "डिस्कॉर्ड,डिसकॉर्ड,ডিসকর্ড,ડિસ્કોર્ડ,டிஸ்கார்ட்,డిస్కార్డ్,ಡಿಸ್ಕಾರ್ಡ್,ഡിസ്കോർഡ്",
            "notion": "नोशन,नोश्न,নোশন,નોશન,நோஷன்,నోషన్,ನೋಶನ್,നോഷൻ",
            "figma": "फिग्मा,फ़िग्मा,ফিগমা,ફિગ્મા,ஃபிக்மா,ఫిగ్మా,ಫಿಗ್ಮಾ,ഫിഗ്മ",
            "safari": "सफारी,सफ़ारी,সাফারি,સફારી,சஃபாரி,సఫారీ,ಸಫಾರಿ,സഫാരി",
            "notes": "नोट्स,নোটস,નોટ્સ,ਨੋਟਸ,நோட்ஸ்,నోట్స్,ನೋಟ್ಸ್,നോട്ട്സ്",
            "calendar": "कैलेंडर,कैलेण्डर,ক্যালেন্ডার,કેલેન્ડર,ਕੈਲੰਡਰ,காலண்டர்,క్యాలెండర్,ಕ್ಯಾಲೆಂಡರ್,കലണ്ടർ",
            "calculator": "कैलकुलेटर,कैल्कुलेटर,ক্যালকুলেটর,કેલ્ક્યુલેટર,ਕੈਲਕੁਲੇਟਰ,கால்குலேட்டர்,క్యాలిక్యులేటర్,ಕ್ಯಾಲ್ಕುಲೇಟರ್,കാൽക്കുലേറ്റർ",
            "photos": "फोटोज,फ़ोटोज़,ফটোস,ફોટોઝ,ஃபோட்டோஸ்,ఫోటోస్,ಫೋಟೋಸ್,ഫോട്ടോസ്",
            "settings": "सेटिंग्स,सेटिंग,সেটিংস,સેટિંગ્સ,ਸੈਟਿੰਗਜ਼,ସେଟିଂସ,செட்டிங்ஸ்,సెట్టింగ్స్,ಸೆಟ್ಟಿಂಗ್ಸ್,സെറ്റിംഗ്സ്",
        ]
        return names.reduce(into: [:]) { table, entry in
            for spelling in entry.value.split(separator: ",") { table[ExactCommands.words(String(spelling)).joined()] = entry.key }
        }
    }()

    public static func scan() -> AppIndex {
        let folders = [
            URL(filePath: "/Applications"), URL(filePath: "/Applications/Utilities"),
            URL(filePath: "/System/Applications"), URL(filePath: "/System/Applications/Utilities"),
            URL(filePath: "/System/Library/CoreServices/Finder.app"),
            // Safari lives in a separate system volume.
            URL(filePath: "/System/Cryptexes/App/System/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications"),
        ]
        var seen = Set<String>()
        var apps: [InstalledApp] = []
        for folder in folders {
            let items = folder.pathExtension == "app"
                ? [folder]
                : (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for url in items where url.pathExtension == "app" {
                let name = url.deletingPathExtension().lastPathComponent
                if seen.insert(name.lowercased()).inserted { apps.append(.init(name: name, url: url)) }
            }
        }
        return AppIndex(apps: apps.sorted { $0.name < $1.name })
    }

    /// One result is a clear match. Several means the user should choose. Empty means nothing is close.
    public func matches(_ spoken: String) -> [InstalledApp] {
        var key = Self.normalize(spoken)
        guard !key.isEmpty else { return [] }
        let keyed = apps.map { (app: $0, key: Self.normalize($0.name)) }
        func pick(_ test: (String) -> Bool) -> [InstalledApp] { keyed.filter { test($0.key) }.map(\.app) }

        let exact = pick { $0 == key }
        if !exact.isEmpty { return exact }
        if let full = Self.nicknames[key] {
            key = full
            let nicknamed = pick { $0 == full }
            if !nicknamed.isEmpty { return nicknamed }
        }
        guard key.count >= 3 else { return [] }
        let prefixed = pick { $0.hasPrefix(key) }
        if !prefixed.isEmpty { return Array(prefixed.prefix(5)) }
        let containing = pick { $0.contains(key) }
        if !containing.isEmpty { return Array(containing.prefix(5)) }
        // Speech can be a letter off, such as "Slot" for "Slack". Only near misses on longer names count.
        guard key.count >= 5 else { return [] }
        return Array(pick { abs($0.count - key.count) <= 1 && Self.distance($0, key) <= 1 }.prefix(5))
    }

    /// The one app with exactly this name, or a nickname that can only mean it. Nil if there is any doubt.
    public func exact(_ name: String) -> InstalledApp? {
        let typed = ExactCommands.words(name).joined(), key = Self.normalize(Self.spoken[typed] ?? typed)
        guard !key.isEmpty else { return nil }
        let named = apps.filter { Self.normalize($0.name) == key }
        guard named.isEmpty else { return named.count == 1 ? named[0] : nil }
        guard let full = Self.nicknames[key] else { return nil }
        let meant = apps.filter { Self.normalize($0.name) == full }
        // "Code" could also mean T3 Code, and "Chrome" could mean Chrome Canary.
        let others = apps.contains { Self.normalize($0.name) != full && ExactCommands.words($0.name).contains(key) }
        return meant.count == 1 && !others ? meant[0] : nil
    }

    static func normalize(_ name: String) -> String {
        String(name.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains).map(Character.init))
    }

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in a.indices {
            var previous = row[0]
            row[0] = i + 1
            for j in b.indices {
                let cost = min(previous + (a[i] == b[j] ? 0 : 1), row[j] + 1, row[j + 1] + 1)
                previous = row[j + 1]
                row[j + 1] = cost
            }
        }
        return row[b.count]
    }
}

/// What to do with the app an agent chose.
public enum AppChoice: Equatable, Sendable {
    case open(InstalledApp)
    /// It is not clear the user meant this one. Ask "Open Figma?" first.
    case confirm(InstalledApp)
    /// Offer a web search. Nothing similar opens instead.
    case notInstalled(String)
}

/// Checks the agent's choice against what the user said.
extension AppIndex {
    public func check(_ chosen: String, saidIn command: String) -> AppChoice {
        guard let app = exact(chosen) ?? startingWith(chosen) else { return .notInstalled(chosen) }
        let key = Self.normalize(app.name)
        // What it could be called, each with how it sounds.
        let own = ExactCommands.words(app.name).filter { $0.count >= 4 && !Self.commonWords.contains($0) }
        let names = Set([key, Self.normalize(chosen)] + Self.nicknames.filter { $0.value == key }.map(\.key) + own)
        var words = ExactCommands.words(command)

        func windows() -> [(range: Range<Int>, text: String)] {
            words.indices.flatMap { start in (1...4).filter { start + $0 <= words.count }.map { (start..<(start + $0), words[start..<(start + $0)].joined()) } }
        }
        func known(_ text: String) -> String { Self.normalize(Self.spoken[text] ?? text) }
        if windows().contains(where: { names.contains(known($0.text)) }) { return .open(app) }

        // Another app's name says nothing about this one, though it may sound like it: "Photoshop" and Photos.
        var namesMissingApp = false
        for window in windows().reversed().sorted(by: { $0.range.count > $1.range.count }) where words[window.range].allSatisfy({ !$0.isEmpty }) {
            let name = known(window.text)
            let isInstalled = exact(name) != nil
            guard isInstalled || Self.wellKnown.contains(name) else { continue }
            if !isInstalled { namesMissingApp = true }
            for index in window.range { words[index] = "" }
        }
        let sounds = names.map(Self.sound)
        if windows().contains(where: { window in words[window.range].allSatisfy { !$0.isEmpty } && sounds.contains { Self.alike(Self.sound(window.text), $0) } }) { return .open(app) }
        guard !namesMissingApp else { return .confirm(app) }

        // "Code editor kholo" names no app, so there is nothing to check it against.
        let left = words.filter { !$0.isEmpty }
        let kinds = Self.kinds.filter { kind in left.contains { kind.words.contains($0) } }
        if kinds.contains(where: { $0.apps.contains(key) }) { return .open(app) }
        return left.allSatisfy { word in kinds.contains { $0.words.contains(word) } || Self.plainWords.contains(word) } && !kinds.isEmpty ? .open(app) : .confirm(app)
    }

    /// "T3 Code" for "T3 Code (Nightly)", if only one app fits. Anything else added makes it another app: Notion Calendar is not Notion.
    private func startingWith(_ name: String) -> InstalledApp? {
        let words = ExactCommands.words(name)
        guard !words.isEmpty else { return nil }
        let found = apps.filter { app in app.name.firstIndex(of: "(").map { ExactCommands.words(String(app.name[..<$0])) == words } == true }
        return found.count == 1 ? found[0] : nil
    }

    // MARK: Sound

    /// How a word sounds, in any script, with letters that speech recognition mixes up written the same.
    static func sound(_ text: String) -> String {
        let latin = text.applyingTransform(.toLatin, reverse: false)?.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) ?? text
        let same: [Character: Character] = ["C": "k", "g": "k", "d": "t", "b": "p", "j": "s"]
        return WordBook.sound(latin).reduce(into: "") { result, letter in
            let letter = same[letter] ?? letter
            if letter != "h", letter != result.last { result.append(letter) }
        }
    }

    static func alike(_ said: String, _ name: String) -> Bool {
        if said == name { return true }
        // "Wordpress" is not Word.
        if said.hasPrefix(name), said.count >= name.count + 2 { return false }
        let a = WordBook.consonants(said), b = WordBook.consonants(name), off = distance(said, name), longest = max(said.count, name.count)
        if a.count >= 2, a == b { return off <= max(2, longest / 2) }
        // One consonant off, such as "figure ma" for Figma, if the word starts the same.
        return min(a.count, b.count) >= 3 && a.prefix(2) == b.prefix(2) && distance(a, b) <= 1 && off <= max(2, longest / 2)
    }

    // MARK: Words that are not names

    /// Parts of app names that do not tell apps apart.
    private static let commonWords: Set<String> = ["microsoft", "google", "apple", "adobe", "visual", "studio", "system", "player", "desktop", "browser", "nightly", "beta", "code", "photo", "image", "time", "machine", "utility", "center", "store", "build"]

    /// People ask for these whether they have them or not.
    private static let wellKnown: Set<String> = Set(Keyterms.commonApps.map(normalize) + """
        photoshop,illustrator,lightroom,premierepro,aftereffects,acrobat,canva,wordpress,whatsapp,instagram,facebook,messenger,snapchat,twitter,linkedin,netflix,hotstar,primevideo,signal,skype,\
        teams,microsoftteams,word,excel,powerpoint,outlook,onenote,onedrive,dropbox,googledrive,googlemeet,gmail,evernote,obsidian,todoist,trello,asana,linear,jira,postman,docker,androidstudio,\
        intellij,pycharm,webstorm,sublimetext,vscode,zed,windsurf,chatgpt,claude,cursor,perplexity,firefox,brave,edge,opera,vlc,obs,steam,blender,davinciresolve,finalcutpro,garageband,imovie,capcut,\
        anydesk,teamviewer,zoom,webex,loom,raycast,iterm,warp,ghostty
        """.split(separator: ",").map(String.init))

    private static func list(_ words: String) -> Set<String> { Set(words.split(separator: ",").flatMap { ExactCommands.words(String($0)) }) }

    /// Words that describe an app, and the well-known apps they fit.
    private static let kinds: [(words: Set<String>, apps: Set<String>)] = [
        (list("code,coding,editor,ide,programming,कोड,कोडिंग,एडिटर,கோட்,எடிட்டர்,కోడ్,ఎడిటర్,ಕೋಡ್,ಎಡಿಟರ್,കോഡ്,എഡിറ്റർ,কোড,এডিটর,કોડ,એડિટર,ਕੋਡ,ਐਡੀਟਰ"),
         ["visualstudiocode", "xcode", "cursor", "zed", "windsurf", "vscodium", "sublimetext", "trae", "kiro", "void", "antigravity", "textedit", "intellijidea", "pycharm", "webstorm", "androidstudio"]),
        (list("browser,internet,web,net,google,website,ब्राउज़र,ब्राउजर,इंटरनेट,பிரவுசர்,உலாவி,బ్రౌజర్,ಬ್ರೌಸರ್,ബ്രൗസർ,ব্রাউজার,બ્રાઉઝર,ਬ੍ਰਾਊਜ਼ਰ"),
         ["safari", "googlechrome", "arc", "firefox", "bravebrowser", "microsoftedge", "helium", "ardia", "opera", "dia", "vivaldi"]),
        (list("meeting,meetings,call,conference,standup,मीटिंग,कॉल,மீட்டிங்,கால்,మీటింగ్,కాల్,ಮೀಟಿಂಗ್,ಕಾಲ್,മീറ്റിംഗ്,കോൾ,মিটিং,কল,મીટિંગ,કૉલ,ਮੀਟਿੰਗ,ਕਾਲ"),
         ["zoomus", "zoom", "microsoftteams", "facetime", "webex", "slack", "discord", "whatsapp"]),
        (list("chat,message,messages,messaging,chatting,sms,चैट,मैसेज,மெசேஜ்,சாட்,మెసేజ్,చాట్,ಮೆಸೇಜ್,ಚಾಟ್,മെസ്സേജ്,ചാറ്റ്,মেসেজ,চ্যাট,મેસેજ,ਮੈਸੇਜ"),
         ["messages", "whatsapp", "telegram", "slack", "discord", "signal", "microsoftteams"]),
        (list("music,song,songs,gaana,gaane,gana,म्यूज़िक,गाना,गाने,பாட்டு,మ్యూజిక్,పాట,ಹಾಡು,പാട്ട്,গান,ગીત,ਗਾਣਾ"), ["spotify", "music", "youtubemusic"]),
        (list("mail,email,emails,inbox,मेल,ईमेल,மெயில்,మెయిల్,ಮೇಲ್,മെയിൽ,মেল,মেইল,મેલ,ਮੇਲ"), ["mail", "microsoftoutlook", "spark", "airmail"]),
        (list("notes,note,writing,likhne,नोट,लिखने"), ["notes", "notion", "obsidian", "bear", "textedit", "stickies", "evernote", "freeform"]),
        (list("design,designing,डिज़ाइन,டிசைன்"), ["figma", "sketch", "canva", "freeform"]),
        (list("terminal,command,shell,console,टर्मिनल,டெர்மினல்"), ["terminal", "ghostty", "iterm", "warp"]),
        (list("calculator,hisaab,hisab,maths,हिसाब"), ["calculator"]),
        (list("camera,selfie,कैमरा,கேமரா,కెమెరా,ಕ್ಯಾಮೆರಾ,ക്യാമറ,ক্যামেরা,કેમેરા,ਕੈਮਰਾ"), ["photobooth", "facetime"]),
        (list("photo,photos,gallery,pictures,tasveer,फोटो,गैलरी,तस्वीरें,ஃபோட்டோ,ఫోటో,ಫೋಟೋ,ഫോട്ടോ,ছবি,ફોટો,ਫੋਟੋ"), ["photos"]),
        (list("preferences,wifi,bluetooth,brightness,wallpaper"), ["systemsettings"]),
        (list("files,file,folder,folders,फाइल,फोल्डर"), ["finder"]),
        (list("password,passwords,पासवर्ड"), ["passwords", "bitwarden", "1password"]),
        (list("video,movie,movies,film,वीडियो"), ["quicktimeplayer", "tv", "vlc", "imovie"]),
        (list("todo,task,tasks,reminder"), ["reminders", "todoist", "things"]),
        (list("map,naksha,नक्शा"), ["maps"]),
        (list("time,alarm,timer,अलार्म"), ["clock"]),
        (list("mausam,मौसम"), ["weather"]),
        (list("dates,schedule"), ["calendar"]),
        (list("ai,assistant"), ["claude", "chatgpt", "siri"]),
    ]

    private static let plainWords: Set<String> = ExactCommands.fillers
        .union(ExactCommands.openWords.flatMap { $0.split(separator: " ").map(String.init) })
        .union(list("""
            wala,wali,wale,app,apps,application,mera,meri,mere,apna,apni,jo,jisme,jisse,ka,ki,ke,ko,se,mein,me,liye,karne,karta,hai,hain,hoon,ek,koi,the,my,a,an,for,to,open,launch,switch,go,start,\
            something,where,i,which,that,one,use,and,aur,do,default,jaana,jana,le,chalo,वाला,वाली,वाले,ऐप,एप,मेरा,मेरी,का,की,के,को,में,लिए,करने,और,என்,ஆப்,ஆப்பை,செயலி,యాప్,నా,ಆಪ್,ಆ್ಯಪ್,ನನ್ನ,ആപ്പ്,എന്റെ,অ্যাপ,আমার,એપ,મારું,ਐਪ,ਮੇਰਾ
            """))
}

public enum Keyterms {
    static let sites = ["YouTube", "Amazon", "Google Maps", "GitHub", "Wikipedia", "Google", "resume", "PDF", "assignment"]
    static let commonApps = [
        "Slack", "Safari", "Google Chrome", "WhatsApp", "Spotify", "Notion", "Figma", "Visual Studio Code", "Cursor",
        "Xcode", "Discord", "Telegram", "Zoom", "Arc", "Notes", "Calendar", "Mail", "Photos", "Terminal", "Music",
    ]

    /// Sarvam accepts 50. Leaves room for sites and common apps.
    public static let maximumOwnWords = 30

    /// The user's own words, then site names and well-known apps they have.
    public static func list(for index: AppIndex, words: [Word] = []) -> [String] {
        let installed = Set(index.apps.map { AppIndex.normalize($0.name) })
        return words.prefix(maximumOwnWords).map(\.text) + sites + commonApps.filter { app in installed.contains { $0.hasPrefix(AppIndex.normalize(app)) } }
    }
}
