import Foundation
import Testing
@testable import VoxCore

@Test func productIcons() {
    #expect(Site.named("Gmail")?.iconURL.lastPathComponent == "gmail_2020q4_48dp.png")
    #expect(Site.named("Google Drive")?.iconURL != Site.named("Gmail")?.iconURL)
    #expect(Site(address: "example.org")?.iconURL.absoluteString == "https://example.org/favicon.ico")
    #expect(Site.youtube.iconURL.host() == "www.youtube.com")
}

@Test func playbackSymbols() {
    #expect(MediaCommand.resume.resultSymbol == "play.fill")
    #expect(MediaCommand.pause.resultSymbol == "pause.fill")
    #expect(MediaCommand.next.resultSymbol == "forward.end.fill")
    #expect(MediaCommand.previous.resultSymbol == "backward.end.fill")
}

@Test func badIconResponses() {
    func response(_ status: Int, _ type: String, _ size: Int = 100) -> HTTPURLResponse {
        HTTPURLResponse(url: Site.github.iconURL, statusCode: status, httpVersion: nil,
                        headerFields: ["Content-Type": type, "Content-Length": String(size)])!
    }
    #expect(SiteIcon.accepts(response(200, "image/png")))
    #expect(!SiteIcon.accepts(response(302, "image/png")))
    #expect(!SiteIcon.accepts(response(200, "text/html")))
    #expect(!SiteIcon.accepts(response(200, "image/png", SiteIcon.limit + 1)))
    #expect(SiteIcon.decode(Data("<html>".utf8)) == nil)
    #expect(SiteIcon.decode(Data(repeating: 0, count: SiteIcon.limit + 1)) == nil)
}

/// Asks the real sites, so it only runs when asked: `VOX_CHECK_ICONS=1 swift test --filter siteIconsArrive`.
@Test(.enabled(if: ProcessInfo.processInfo.environment["VOX_CHECK_ICONS"] != nil)) func siteIconsArrive() async {
    var missing: [String] = []
    for site in Site.all where await SiteIcon.load(site) == nil { missing.append(site.name) }
    print("No icon for \(missing.count) of \(Site.all.count): \(missing.joined(separator: ", "))")
    #expect(missing.count < 15)
}
