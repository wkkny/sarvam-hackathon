import Foundation
import VoxCore

// Usage: voxprobe decide [claude|codex|openCode] [model] [only=text] ["try=phrase"...]
// "only" runs the phrases with that text. "try" runs phrases of your own with the apps on this Mac, without scoring.
// Asks the agent installed on this Mac what each phrase means, one straight after another. Runs nothing.
// "|" separates the phrase from what is right: "/" between choices, "," between actions in order.

private let plain = """
    whats up kholo|open_app:WhatsApp
    Slack holder|open_app:Slack
    notion wala app khol do|open_app:Notion
    figure ma kholo|open_app:Figma
    vs court open karo|open_app:Visual Studio Code
    dis cord aur zoom dono kholo|open_app:Discord,open_app:Zoom
    code editor kholo|open_app:Visual Studio Code
    Photoshop kholo|not_installed/answer/ask_user
    स्पॉटिफाई खोलो|open_app:Spotify
    gaana band karo|control_media:pause
    ruk jao yaar|control_media:pause
    agla gaana|control_media:next
    pichla wala phir se lagao|control_media:previous
    play|control_media:resume
    YouTube wala pause karo|control_media:pause@youtube
    Kesariya chala do|play:spotify
    YouTube pe Arijit ke gaane lagao|open_search:youtube
    kuch chill sa laga do|play:spotify
    Pushpa 3 ka trailer dikhao|open_search:youtube
    Amazon par wireless headphones dhoondo|open_search:amazon
    aas paas ke achhe biryani wale dikhao|open_search:maps
    Google karo best laptop under 60000|open_search:google
    aaj ka cricket score|look_up
    Bangalore mein aaj baarish hogi kya|look_up
    petrol ka daam kya chal raha hai|look_up
    recursion kya hota hai|answer
    15 percent of 2400 kitna hua|answer
    good morning ko Tamil mein kya bolte hain|answer
    India ka PM kaun hai|look_up/answer
    kal wala resume PDF kholo|find_files
    login ka bug theek karo aur tests chala do|work
    is project mein hooks kahan use hue hain|work
    React hooks kya hote hain|answer
    kal subah mummy ko call karna yaad dilana|save_for_later
    Slack kholo aur gaana band karo|open_app:Slack,control_media:pause
    இந்த பாட்டை நிறுத்து|control_media:pause
    வாட்ஸ்அப் திற|open_app:WhatsApp
    volume wagera chhodo video rok do|control_media:pause
    spotty fy kholo zara|open_app:Spotify
    canva kholo|open_site:Canva
    open my Gmail|open_site:Gmail
    Can you open my Gmail?|open_site:Gmail
    mera Gmail check karna hai|open_site:Gmail
    Can you open linkedin.com?|open_site:LinkedIn
    अ, LinkedIn खोलना।|open_site:LinkedIn
    G mail kholo zara|open_site:Gmail
    HDFC bank ki website kholo|open_site
    income tax ki site kholo|open_site
    open blaxel.ai|open_site:blaxel.ai
    Slack ki website kholo|open_site:Slack
    Gmail aur Slack kholo|open_site:Gmail,open_app:Slack
    Flipkart pe joote dikhao|open_search:Flipkart
    Gmail mein Zomato wali mail dhundo|open_search:Gmail
    what is my GitHub username|use_mac:small
    mera GitHub username kya hai|use_mac:small
    Can you see my screen?|see_screen
    meri screen pe kya dikh raha hai|see_screen
    yeh error kya hai|see_screen
    is page ko summarise karo|see_screen
    translate this to Hindi|see_screen
    என் ஸ்க்ரீன்ல என்ன இருக்கு|see_screen
    yeh gaana kiska hai|see_screen/look_up/answer/use_mac
    yeh mail kisne bheja hai|see_screen
    battery kitni bachi hai|use_mac:small
    mere Mac mein kitni jagah khaali hai|use_mac:small
    show my open pull requests on GitHub|use_mac/open_search:github
    Claude se pucho mera IP address kya hai|use_mac:claude
    my name on git|use_mac
    Downloads folder saaf kar do|use_mac
    settings mein jana hai|open_app:System Settings
    meeting wala app kholo|open_app:Zoom/ask_user
    votsap aur slek kholo|open_app:WhatsApp,open_app:Slack
    phir se chalu karo gaana|control_media:resume
    iske baad wala gaana laga|control_media:next
    Tum Hi Ho|play:spotify
    lofi laga do padhai ke liye|play:spotify
    YouTube pe SQL ka tutorial dikhao|open_search:youtube
    GitHub pe swift argument parser dhundo|open_search:github
    Wikipedia pe Chandrayaan 3 kholo|open_search:wikipedia
    kal India ka match kisne jeeta|look_up
    dollar abhi kitne rupaye ka hai|look_up
    iPhone 19 kab launch hua|look_up
    ek achha sa birthday message likh do dost ke liye|answer
    HTTP 404 ka matlab|answer
    pichle hafte wali budget sheet kholo|find_files
    is error ko theek kar do|work
    is video ko roko aur Notes kholo|control_media:pause,open_app:Notes
    Slack mat kholo, Discord kholo|open_app:Discord
    last commit mein kya change hua tha|work
    Spotify band karo YouTube pe Kesariya chalao|control_media:pause@spotify,open_search:youtube
    bijli ka bill bharna hai 5 tareekh ko, yaad rakhna|save_for_later
    टेस्ट चला के बताओ पास हुए या नहीं|work
    இன்னைக்கு சென்னைல மழை வருமா|look_up
    """

/// Said while Claude is working in `vox`, and nothing is playing.
private let withTask = """
    Claude se bolo login ka bug theek kare aur tests likhe|work:big,claude
    Codex, shop-api project ke tests chala do|work:small,codex,shop-api
    fn key kaunsi file mein handle hoti hai|work:small
    portfolio site mein dark mode add karo|work:big,portfolio
    aur logout button bhi add karo|work:big,continues
    Claude ka kaam kahan tak pahuncha|task_control:status
    rok do usko|task_control:stop
    Claude ko rok do|task_control:stop,claude
    ask Codex to review the last commit|work:big,codex
    write unit tests for the date parser in vox|work:big,vox
    how many TODO comments are in shop-api|work:small,shop-api
    is the task done yet|task_control:status
    rename the variable usr to user in main.swift|work:small
    login பக்கத்துல இருக்குற bug-ஐ சரி பண்ணு|work:big
    Claude கிட்ட சொல்லி checkout page-ஐ புதுசா design பண்ண சொல்லு|work:big,claude
    vox project-ல எத்தனை Swift files இருக்கு|work:small,vox
    வேலை எவ்வளவு தூரம் முடிஞ்சது|task_control:status
    Codex-ஐ நிறுத்து|task_control:stop,codex
    tests ஓட விட்டு pass ஆகுதான்னு சொல்லு|work:small
    Slack kholo aur Claude se bolo README mein install steps likhe|open_app:Slack,work:claude
    """

private func show(_ action: Action, _ state: DecisionState, _ command: String) -> (tool: String, details: [String]) {
    switch action {
    case .openApp(let name):
        switch state.apps.check(name, saidIn: command) {
        case .open(let app): ("open_app", [app.name])
        case .confirm(let app): ("confirm", [app.name])
        case .notInstalled(let name): ("not_installed", [name])
        }
    case .media(let media, let player): ("control_media", [(media == .resume ? "resume" : media.rawValue) + (player.map { "@" + $0.rawValue } ?? "")])
    case .playOnSpotify(let query): ("play", ["spotify", query])
    case .siteSearch(let site, let query): ("open_search", [site.name, site.name.lowercased().replacing("google ", with: ""), query])
    case .openSite(let site): ("open_site", [site.name])
    case .webSearch(let query): ("open_search", ["google", query])
    case .lookUp(let query): ("look_up", [query])
    case .answer(let text, let language): ("answer", [text, language ?? "-"])
    case .findFile(let query, let type, let day): ("find_files", [query, type ?? "-", day ?? "-"])
    case .work(let work): (work.isOnMac ? "use_mac" : "work", [work.size.rawValue, work.agent?.rawValue, work.project, work.continues ? "continues" : nil, work.task].compactMap(\.self))
    case .controlTask(let command, let agent): ("task_control", [command.rawValue, agent?.rawValue].compactMap(\.self))
    case .saveForLater(let text): ("save_for_later", [text])
    case .rememberWord(let word): ("remember_word", [word.text])
    case .lookAtScreen: ("see_screen", [])
    case .askUser(let question): ("ask_user", [question])
    case .startFocus: ("start_focus", [])
    }
}

private func isRight(_ got: [(tool: String, details: [String])], _ wanted: String) -> Bool {
    // "work:big,claude" has commas of its own. A new action always starts with a tool's name.
    var parts: [String] = []
    for part in wanted.split(separator: ",").map(String.init) {
        if parts.isEmpty || part.contains(":") || part.contains("_") { parts.append(part) } else { parts[parts.count - 1] += "," + part }
    }
    return parts.count == got.count && zip(got, parts).allSatisfy { got, choices in
        choices.split(separator: "/").contains { choice in
            let pieces = choice.split(separator: ":", maxSplits: 1).map(String.init)
            let details = pieces.count > 1 ? pieces[1].split(separator: ",").map(String.init) : []
            return pieces[0] == got.tool && details.allSatisfy { wanted in got.details.contains { $0 == wanted || $0.hasPrefix(wanted + "@") } }
        }
    }
}

func measureDecisions(_ arguments: [String]) async {
    let only = arguments.first { $0.hasPrefix("only=") }?.dropFirst(5), names = arguments.filter { !$0.contains("=") }
    guard let agent = CodingAgent(rawValue: names.first ?? "claude") else { return print("Use claude, codex or openCode") }
    let model: String? = if names.count > 1 { names[1] } else { agent.fastest(of: (try? await BackupModel(agent, model: nil)?.models()) ?? []) }
    guard let decider = await Decider(agent, model: model) else { return print("\(agent.title) is not installed") }
    let apps = AppIndex(apps: ["Slack", "WhatsApp", "Google Chrome", "Visual Studio Code", "Spotify", "Notion", "Figma", "Notes", "Calendar", "Mail", "Photos", "Terminal", "Zoom", "Discord", "System Settings"].map {
        InstalledApp(name: $0, url: URL(filePath: "/Applications/\($0).app"))
    })
    let projects = ["vox", "shop-api", "portfolio"]
    let running = AgentTask(agent: .claude, project: Project(folder: URL(filePath: "/code/vox")), size: .big, request: "settings page mein naya section banao", state: .working)
    let states = [DecisionState(apps: apps, front: "Google Chrome", playing: .init(player: "Spotify", isPaused: false), projects: projects),
                  DecisionState(apps: apps, front: "Google Chrome", projects: projects, latestTask: running)]
    let own = arguments.filter { $0.hasPrefix("try=") }.map { (state: DecisionState(apps: .scan(), front: "Safari", projects: projects, latestTask: running), parts: [String($0.dropFirst(4)), "?"]) }
    let phrases = !own.isEmpty ? own : [plain, withTask].enumerated().flatMap { index, list in list.split(separator: "\n").map { (state: states[index], parts: $0.split(separator: "|").map(String.init)) } }
        .filter { only == nil || $0.parts[0].contains(only!) }

    await decider.warmUp()
    try? await Task.sleep(for: .seconds(2))
    let clock = ContinuousClock()
    var times: [Double] = [], right = 0, exact = 0, wrongExact = 0
    for (state, parts) in phrases {
        let command = parts[0], wanted = parts[1]
        if let action = ExactCommands.action(for: command, apps: apps, taskRunning: state.latestTask != nil) {
            exact += 1
            if wanted == "?" { print("exact: \(action)") } else if !isRight([show(action, state, command)], wanted) { wrongExact += 1; print("EXACT WRONG \(command) -> \(action)") }
        }
        let start = clock.now
        var got: [(tool: String, details: [String])] = [], problem = ""
        do {
            let plan = try await decider.decide(command, state: state, language: .hinglish).openingSites(insteadOf: state.apps)
            got = plan.actions.map { show($0, state, command) }
            if plan.missed > 0 { problem = " MISSED \(plan.missed)" }
        } catch { problem = " FAILED \(error)" }
        let time = (clock.now - start) / .seconds(1), good = problem.isEmpty && (wanted == "?" || isRight(got, wanted))
        times.append(time)
        if good { right += 1 }
        print("\(good ? "  " : "X ")\(String(format: "%.2f", time)) \(command) -> \(got.map { "\($0.tool)\($0.details)" }.joined(separator: " + "))\(problem)\(good ? "" : "  WANTED \(wanted)")")
    }
    await decider.stop()
    guard !times.isEmpty else { return }
    let sorted = times.sorted()
    print("\(agent.title) \(model ?? "default"): \(right)/\(times.count) right, median \(String(format: "%.2f", sorted[sorted.count / 2])) s, p90 \(String(format: "%.2f", sorted[sorted.count * 9 / 10])) s. Exact without AI: \(exact), wrong \(wrongExact)")
}
