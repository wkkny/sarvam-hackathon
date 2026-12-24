import Foundation
import ImageIO
import UniformTypeIdentifiers

extension MediaCommand {
    public var resultSymbol: String {
        switch self {
        case .resume: "play.fill"
        case .pause: "pause.fill"
        case .next: "forward.end.fill"
        case .previous: "backward.end.fill"
        }
    }
}

extension Site {
    /// First-party artwork for products whose root favicon is small, shared or behind sign-in.
    public var iconURL: URL {
        let address = switch name {
        case "Gmail": "www.gstatic.com/images/branding/product/2x/gmail_2020q4_48dp.png"
        case "YouTube", "YouTube Studio": "www.youtube.com/s/desktop/12d6b690/img/favicon_144x144.png"
        case "LinkedIn": "static.licdn.com/aero-v1/sc/h/al2o9zrvru7aqj8e1x2rzsrca"
        case "GitHub": "github.githubassets.com/favicons/favicon.png"
        case "Instagram": "www.instagram.com/static/images/ico/apple-touch-icon-180x180-precomposed.png/2e6208f6ea29.png"
        case "Flipkart": "static-assets-web.flixcart.com/apex-static/images/fk-lite-assets/app-icons/app-icon_192x192.png"
        case "WhatsApp Web": "static.whatsapp.net/rsrc.php/yI/r/EoOh62-jiPS.webp"
        case "Google Drive": "ssl.gstatic.com/images/branding/product/2x/drive_2020q4_48dp.png"
        case "Wikipedia": "en.wikipedia.org/static/apple-touch/wikipedia.png"
        case "X": "abs.twimg.com/favicons/twitter.3.ico"
        case "Google Maps": "www.gstatic.com/images/branding/product/2x/maps_48dp.png"
        case "Google Docs": "ssl.gstatic.com/images/branding/product/2x/docs_2020q4_48dp.png"
        case "Google Sheets": "ssl.gstatic.com/images/branding/product/2x/sheets_2020q4_48dp.png"
        case "Google Slides": "ssl.gstatic.com/images/branding/product/2x/slides_2020q4_48dp.png"
        case "Google Calendar": "ssl.gstatic.com/images/branding/product/2x/calendar_2020q4_48dp.png"
        case "Google Meet": "ssl.gstatic.com/images/branding/product/2x/meet_2020q4_48dp.png"
        case "Google Photos": "www.gstatic.com/images/branding/product/2x/photos_48dp.png"
        case "Google Translate": "www.gstatic.com/images/branding/product/2x/translate_48dp.png"
        case "Gemini": "www.gstatic.com/lamda/images/gemini_sparkle_4g_512_lt_f94943af3be039176192d.png"
        case "Discord": "discord.com/assets/favicon.ico"
        case "ChatGPT": "cdn.oaistatic.com/assets/apple-touch-icon-mz9nytnj.webp"
        case "Notion": "www.notion.com/front-static/logo-ios.png"
        case "npm": "static-production.npmjs.com/58a19602036db1daee0d7863c94673a4.png"
        case "Blinkit": "layout.grofer.io/themes/custom/grofers/favicon.ico"
        default: home.host()! + "/favicon.ico"
        }
        return URL(string: "https://" + address)!
    }

    /// Used when an address above has moved.
    var favicon: URL { URL(string: "https://" + home.host()! + "/favicon.ico")! }
}

/// Many sites keep their icon on another host. A login page it leads to is not an image, so it is refused later.
private final class SecureRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { request.url?.scheme == "https" ? request : nil }
}

public enum SiteIcon {
    static let limit = 256 * 1024
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 4
        return URLSession(configuration: config, delegate: SecureRedirects(), delegateQueue: nil)
    }()

    static func accepts(_ response: URLResponse) -> Bool {
        // Some servers do not say what an icon is. `decode` checks that too.
        (response as? HTTPURLResponse)?.statusCode == 200 && (response.mimeType?.hasPrefix("image/") == true || response.mimeType == "application/octet-stream")
            && response.expectedContentLength <= limit
    }

    static func decode(_ data: Data) -> CGImage? {
        guard data.count <= limit, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source), let format = UTType(type as String),
              [UTType.png, .jpeg, .ico, .webP, .gif].contains(format) else { return nil }
        let index = (0..<CGImageSourceGetCount(source)).max { width(source, $0) < width(source, $1) } ?? 0
        guard (1...2048).contains(width(source, index)),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let height = properties[kCGImagePropertyPixelHeight] as? Int, (1...2048).contains(height) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 64,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }

    private static func width(_ source: CGImageSource, _ index: Int) -> Int {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        return properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
    }

    private static func cacheFile(_ site: Site) -> URL {
        let url = site.iconURL
        let folder = URL.cachesDirectory.appending(path: "Vox/SiteIcons")
        return folder.appending(path: url.host()! + "-" + url.lastPathComponent)
    }

    public static func cached(_ site: Site) -> CGImage? {
        (try? Data(contentsOf: cacheFile(site))).flatMap(decode)
    }

    @concurrent public static func load(_ site: Site) async -> CGImage? {
        if let image = cached(site) { return image }
        for url in site.iconURL == site.favicon ? [site.favicon] : [site.iconURL, site.favicon] {
            if let data = try? await download(url) { return save(data, for: site) }
        }
        return nil
    }

    private static func save(_ data: Data, for site: Site) -> CGImage? {
        let file = cacheFile(site)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return decode(data)
    }

    /// Nil unless it is an image.
    private static func download(_ url: URL) async throws -> Data? {
        let (bytes, response) = try await session.bytes(from: url)
        defer { bytes.task.cancel() }
        guard accepts(response) else { return nil }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { return nil }
            data.append(byte)
        }
        return decode(data) == nil ? nil : data
    }
}
