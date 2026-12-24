import Foundation
import Testing
@testable import VoxCore

private func index(_ names: String...) -> AppIndex { AppIndex(apps: names.map { InstalledApp(name: $0, url: URL(filePath: "/Applications/\($0).app")) }) }
private let mac = index("Slack", "Mail", "Calendar", "Notes", "Discord")

@Test(arguments: [
    ("open my Gmail", "mail.google.com"), ("Can you open my Gmail?", "mail.google.com"), ("Gmail kholo", "mail.google.com"), ("open gmail.com", "mail.google.com"), ("open G mail", "mail.google.com"), ("मेरा जीमेल खोलो", "mail.google.com"), ("ஜிமெயில் திற", "mail.google.com"),
    ("Can you open linkedin.com?", "www.linkedin.com"), ("LinkedIn खोलना।", "www.linkedin.com"), ("open linkedin dot com", "www.linkedin.com"), ("open www.linkedin.com.", "www.linkedin.com"),
    ("Can you open youtube.com?", "www.youtube.com"), ("YouTube kholo", "www.youtube.com"), ("यूट्यूब खोलो", "www.youtube.com"), ("Google kholo", "www.google.com"),
    ("open blaxel.ai", "blaxel.ai"), ("example.co.in kholo", "example.co.in"), ("Slack ki website kholo", "app.slack.com"), ("open the GitHub website", "github.com"),
])
func opensSitesAtOnce(command: String, host: String) {
    guard case .openSite(let site)? = ExactCommands.action(for: command, apps: mac) else { Issue.record("\(command) did not open a site"); return }
    #expect(site.home.host() == host)
    #expect(site.home.scheme == "https")
}

@Test func appsComeBeforeSites() {
    #expect(ExactCommands.action(for: "Slack kholo", apps: mac) == .openApp(name: "Slack"))
    #expect(ExactCommands.action(for: "can you open Discord?", apps: mac) == .openApp(name: "Discord"))
    // GitHub Desktop could be meant, so the agent decides.
    #expect(ExactCommands.action(for: "GitHub kholo", apps: index("GitHub Desktop")) == nil)
    let plan = Plan(actions: [.openApp(name: "LinkedIn"), .openApp(name: "Slack"), .openApp(name: "Photoshop")])
    #expect(plan.openingSites(insteadOf: mac).actions == [.openSite(Site.named("LinkedIn")!), .openApp(name: "Slack"), .openApp(name: "Photoshop")])
}

@Test(arguments: ["open main.swift", "notes.md kholo", "open resume.pdf", "Gmail mat kholo", "Gmail aur Slack kholo", "open Gmail and search invoice", "open linkedin.com and gmail.com", "Gmail kholo?", "can you open the door", "open blaxel.ai in Chrome"])
func leavesUnclearSitesToTheAgent(command: String) {
    #expect(ExactCommands.action(for: command, apps: mac) == nil)
}

@Test func anAgentsAddressMustMatchWhatWasSaid() {
    func host(_ name: String?, _ address: String?, _ command: String) -> String? { Site.chosen(name: name, address: address, saidIn: command)?.home.host() }
    #expect(host("HDFC Bank", "hdfcbank.com", "HDFC bank ki website kholo") == "hdfcbank.com")
    #expect(host("Income Tax", "https://www.incometax.gov.in/", "income tax ki site kholo") == "incometax.gov.in")
    #expect(host("HDFC Bank", "hdfc-login.xyz", "HDFC bank ki website kholo") == nil)
    #expect(host("My college", "evil.example", "mere college ki site kholo") == nil)
    // The name is one Vox knows, so a wrong address does not matter.
    #expect(host("Gmail", "gmai1.com", "Gmail kholo") == "mail.google.com")
    #expect(host("Blaxel", nil, "blaxel.ai kholo") == "blaxel.ai")
    for address in ["javascript:alert(1)", "file:///etc", "user@evil.com", "evil.com/path", "a b.com", "localhost", "192.168.1.1", "evil.com:80"] { #expect(Site(address: address) == nil) }
}
