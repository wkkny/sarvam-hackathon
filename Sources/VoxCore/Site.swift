import Foundation

/// A website Vox can go straight to, and search if it knows how.
public struct Site: Equatable, Sendable {
    public let name: String
    public let home: URL
    /// The results page, with "%@" where the search goes.
    let results: String?

    private init(_ name: String, _ home: String, _ results: String? = nil) {
        self.name = name
        self.home = URL(string: "https://" + home)!
        self.results = results.map { "https://" + $0 }
    }

    public var canSearch: Bool { results != nil }

    // MARK: Sites Vox knows

    public static let youtube = Site("YouTube", "www.youtube.com", "www.youtube.com/results?search_query=%@")
    public static let amazon = Site("Amazon", "www.amazon.in", "www.amazon.in/s?k=%@")
    public static let maps = Site("Google Maps", "www.google.com/maps", "www.google.com/maps/search/?api=1&query=%@")
    public static let github = Site("GitHub", "github.com", "github.com/search?q=%@")
    public static let wikipedia = Site("Wikipedia", "en.wikipedia.org", "en.wikipedia.org/w/index.php?search=%@")

    /// The ones offered to Sarvam's router, by the name it uses.
    static let routed: [(id: String, site: Site)] = [("youtube", youtube), ("amazon", amazon), ("maps", maps), ("github", github), ("wikipedia", wikipedia)]

    /// Each with what people call it. The site's own name and address are added below.
    private static let known: [(site: Site, names: String)] = [
        (youtube, ""), (amazon, "amazon india,अमेज़न,अमेजन,ऐमज़ॉन,அமேசான்,అమెజాన్,ಅಮೆಜಾನ್,ആമസോൺ,আমাজন,એમેઝોન,ਐਮਾਜ਼ਾਨ"),
        (maps, "गूगल मैप्स,गूगल मैप"), (github, "गिटहब,गिट हब,கிட்ஹப்,గిట్‌హబ్"), (wikipedia, "विकिपीडिया"),
        (Site("Gmail", "mail.google.com", "mail.google.com/mail/#search/%@"), "gmail.com,google mail,जीमेल,जी मेल,ஜிமெயில்,జీమెయిల్,ಜಿಮೇಲ್,ಜೀಮೇಲ್,ജിമെയിൽ,জিমেইল,જીમેલ,ਜੀਮੇਲ,ଜିମେଲ"),
        (Site("Google", "www.google.com", "www.google.com/search?q=%@"), "गूगल"),
        (Site("Google Drive", "drive.google.com", "drive.google.com/drive/search?q=%@"), "drive,गूगल ड्राइव"),
        (Site("Google Docs", "docs.google.com/document"), "docs,गूगल डॉक्स"), (Site("Google Sheets", "docs.google.com/spreadsheets"), "sheets,गूगल शीट्स"),
        (Site("Google Slides", "docs.google.com/presentation"), "slides"), (Site("Google Calendar", "calendar.google.com"), "गूगल कैलेंडर"),
        (Site("Google Meet", "meet.google.com"), "meet,गूगल मीट"), (Site("Google Photos", "photos.google.com"), "गूगल फोटोज"), (Site("Google Translate", "translate.google.com"), ""),
        (Site("Gemini", "gemini.google.com"), "google gemini"), (Site("YouTube Music", "music.youtube.com", "music.youtube.com/search?q=%@"), ""), (Site("YouTube Studio", "studio.youtube.com"), ""),
        (Site("LinkedIn", "www.linkedin.com", "www.linkedin.com/search/results/all/?keywords=%@"), "लिंक्डइन,लिंकडइन,लिंक्डिन,லிங்க்ட்இன்,లింక్డ్ఇన్,ಲಿಂಕ್ಡ್ಇನ್,ലിങ്ക്ഡ്ഇൻ,লিঙ্কডইন,લિંક્ડઇન,ਲਿੰਕਡਇਨ"),
        (Site("Instagram", "www.instagram.com"), "insta,इंस्टाग्राम,इंस्टा,இன்ஸ்டாகிராம்,ఇన్‌స్టాగ్రామ్,ಇನ್‌ಸ್ಟಾಗ್ರಾಮ್,ഇൻസ്റ്റാഗ്രാം,ইনস্টাগ্রাম,ઇન્સ્ટાગ્રામ,ਇੰਸਟਾਗ੍ਰਾਮ"),
        (Site("Facebook", "www.facebook.com", "www.facebook.com/search/top?q=%@"), "fb,फेसबुक,ஃபேஸ்புக்,ఫేస్‌బుక్,ಫೇಸ್‌ಬುಕ್,ഫേസ്ബുക്ക്,ফেসবুক,ફેસબુક,ਫੇਸਬੁੱਕ"),
        (Site("X", "x.com", "x.com/search?q=%@"), "twitter,twitter.com,ट्विटर,ட்விட்டர்,ట్విట్టర్"),
        (Site("Reddit", "www.reddit.com", "www.reddit.com/search/?q=%@"), "रेडिट"), (Site("WhatsApp Web", "web.whatsapp.com"), "whatsapp"), (Site("Telegram", "web.telegram.org"), ""),
        (Site("Discord", "discord.com/app"), ""), (Site("Spotify", "open.spotify.com", "open.spotify.com/search/%@"), ""), (Site("Quora", "www.quora.com", "www.quora.com/search?q=%@"), ""),
        (Site("Pinterest", "www.pinterest.com", "www.pinterest.com/search/pins/?q=%@"), ""), (Site("Medium", "medium.com", "medium.com/search?q=%@"), ""), (Site("Substack", "substack.com"), ""),
        (Site("Flipkart", "www.flipkart.com", "www.flipkart.com/search?q=%@"), "फ्लिपकार्ट,ஃபிளிப்கார்ட்,ఫ్లిప్‌కార్ట్"), (Site("Myntra", "www.myntra.com", "www.myntra.com/%@"), "मिंत्रा"),
        (Site("Meesho", "www.meesho.com", "www.meesho.com/search?q=%@"), "मीशो"), (Site("Ajio", "www.ajio.com", "www.ajio.com/search/?text=%@"), ""), (Site("Nykaa", "www.nykaa.com", "www.nykaa.com/search/result/?q=%@"), ""),
        (Site("Blinkit", "blinkit.com", "blinkit.com/s/?q=%@"), ""), (Site("Zepto", "www.zepto.com"), ""), (Site("BigBasket", "www.bigbasket.com", "www.bigbasket.com/ps/?q=%@"), ""),
        (Site("Swiggy", "www.swiggy.com", "www.swiggy.com/search?query=%@"), "स्विगी"), (Site("Zomato", "www.zomato.com"), "ज़ोमैटो,जोमैटो"),
        (Site("IRCTC", "www.irctc.co.in"), "आईआरसीटीसी"), (Site("MakeMyTrip", "www.makemytrip.com"), ""), (Site("Goibibo", "www.goibibo.com"), ""), (Site("BookMyShow", "in.bookmyshow.com"), ""), (Site("DigiLocker", "www.digilocker.gov.in"), ""),
        (Site("Netflix", "www.netflix.com", "www.netflix.com/search?q=%@"), "नेटफ्लिक्स"), (Site("Prime Video", "www.primevideo.com", "www.primevideo.com/search?phrase=%@"), "amazon prime"),
        (Site("JioHotstar", "www.hotstar.com"), "hotstar,jio hotstar,हॉटस्टार"), (Site("Twitch", "www.twitch.tv", "www.twitch.tv/search?term=%@"), ""),
        (Site("ChatGPT", "chatgpt.com"), "chat gpt,चैट जीपीटी"), (Site("Claude", "claude.ai"), ""), (Site("Perplexity", "www.perplexity.ai", "www.perplexity.ai/search?q=%@"), ""), (Site("Sarvam", "www.sarvam.ai"), "sarvam ai"),
        (Site("Hugging Face", "huggingface.co", "huggingface.co/search/full-text?q=%@"), ""), (Site("Vercel", "vercel.com"), ""), (Site("Stack Overflow", "stackoverflow.com", "stackoverflow.com/search?q=%@"), ""),
        (Site("npm", "www.npmjs.com", "www.npmjs.com/search?q=%@"), ""), (Site("Hacker News", "news.ycombinator.com"), ""), (Site("Product Hunt", "www.producthunt.com"), ""), (Site("LeetCode", "leetcode.com"), "leet code"),
        (Site("Notion", "www.notion.so"), "notion.com"), (Site("Figma", "www.figma.com"), ""), (Site("Canva", "www.canva.com"), "कैनवा"), (Site("Linear", "linear.app"), ""), (Site("Trello", "trello.com"), ""),
        (Site("Outlook", "outlook.live.com/mail"), "outlook.com,hotmail"), (Site("Slack", "app.slack.com/client"), "slack.com"),
    ]

    static var all: [Site] { known.map(\.site) }

    private static let byName: [String: Site] = {
        var table: [String: Site] = [:]
        for (site, names) in known {
            let address = site.home.host()!.replacing(/^www\./, with: "")
            // "mail.google.com" is Gmail, though "docs.google.com" is shared, so the first one keeps it.
            for name in [site.name, address] + names.split(separator: ",").map(String.init) {
                let key = ExactCommands.words(name).joined()
                if table[key] == nil { table[key] = site }
            }
        }
        return table
    }()

    /// "Gmail", "जीमेल", "linkedin.com" or "Linked In". Nil unless it is exactly one Vox knows.
    public static func named(_ spoken: String) -> Site? {
        let words = ExactCommands.words(spoken)
        let key = (words.first == "www" ? words.dropFirst() : words[...]).joined()
        return byName[key] ?? AppIndex.spoken[key].flatMap { byName[$0] }
    }

    // MARK: Any other site

    private static let endings: Set<String> = ["com", "in", "org", "net", "io", "ai", "dev", "app", "co", "gov", "edu", "me", "so", "xyz", "tv", "tech", "info", "shop", "store", "site", "online"]

    /// Only a plain address such as "example.co.in". The page always opens over HTTPS.
    /// `spoken` accepts only common endings, because "main.swift" and "notes.md" look the same.
    init?(address: String, spoken: Bool = false) {
        var host = address.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        for start in ["https://", "http://", "www."] where host.hasPrefix(start) { host.removeFirst(start.count) }
        while let last = host.last, "/.,।!".contains(last) { host.removeLast() }
        guard host.count <= 100, host.wholeMatch(of: /([a-z0-9]([a-z0-9\-]*[a-z0-9])?\.)+[a-z]{2,20}/) != nil,
              !spoken || Self.endings.contains(String(host.split(separator: ".").last!)) else { return nil }
        if let known = Self.named(host) { self = known } else { self.init(host, host) }
    }

    /// The site an agent chose. An address it came up with must match what the user said, so a wrong or
    /// made-up one never opens. Nil means search for it instead.
    static func chosen(name: String?, address: String?, saidIn command: String) -> Site? {
        // An address said in full is the clearest of all.
        let said = said(in: command)
        if let address, let site = Site(address: address), said.contains(site) { return site }
        if let site = name.flatMap(named) { return site }
        guard let address, let site = Site(address: address) else { return said.count == 1 ? said[0] : nil }
        let words = ExactCommands.words(command), parts = site.home.host()!.split(separator: ".").map(String.init)
        // The part someone registers: "hdfcbank" in "netbanking.hdfcbank.com", "incometax" in "incometax.gov.in".
        let ending = parts.count > 2 && ["co", "gov", "ac", "org", "com", "net", "nic"].contains(parts[parts.count - 2]) ? 2 : 1
        guard parts.count > ending else { return nil }
        let owner = parts[parts.count - ending - 1].replacing("-", with: "")
        if byName[ExactCommands.words(site.home.host()!).joined()] != nil { return site }
        let sound = AppIndex.sound(owner)
        let isSaid = words.indices.contains { start in
            (1...4).contains { length in
                guard start + length <= words.count else { return false }
                let text = words[start..<(start + length)].joined()
                return text == owner || owner.count >= 4 && AppIndex.sound(text) == sound
            }
        }
        return isSaid ? site : nil
    }

    /// Addresses in the command, such as "linkedin.com" or "linkedin dot com".
    static func said(in command: String) -> [Site] {
        let text = command.lowercased().replacing(/\s+(dot|डॉट)\s+/, with: ".").replacing(/\.\s*(कॉम|காம்|కామ్)/, with: ".com")
        return text.split(whereSeparator: \.isWhitespace).compactMap { Site(address: String($0).trimmingCharacters(in: .punctuationCharacters), spoken: true) }
    }
}

extension Plan {
    /// "LinkedIn kholo" without the app opens the website, instead of saying it is not installed.
    public func openingSites(insteadOf apps: AppIndex) -> Plan {
        Plan(actions: actions.map { action in
            guard case .openApp(let name) = action, apps.exact(name) == nil, !apps.names(name), let site = Site.named(name) else { return action }
            return .openSite(site)
        }, missed: missed)
    }
}

extension AppIndex {
    /// Whether the name is part of an app's name, so the app could be meant: "GitHub" and GitHub Desktop.
    func names(_ name: String) -> Bool {
        let key = ExactCommands.words(name).joined()
        return apps.contains { ExactCommands.words($0.name).contains(key) }
    }
}
