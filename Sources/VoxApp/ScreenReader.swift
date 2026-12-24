import AppKit
import ApplicationServices
import ScreenCaptureKit
import Vision
import VoxCore

/// Reads the window the user is looking at, once, when a command refers to it. Nothing is saved.
enum ScreenReader {
    static let key = "looksAtScreen"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    enum Failure: Error { case needsPermission, noWindow }

    static func read() async throws -> ScreenContent {
        guard let window = frontWindow() else { throw Failure.noWindow }
        var screen = ScreenContent(app: window.app, title: window.title, selection: await selection(in: window.pid))
        guard CGPreflightScreenCaptureAccess() else {
            // Selected text needs no picture.
            if screen.selection != nil { return screen }
            CGRequestScreenCaptureAccess()
            throw Failure.needsPermission
        }
        screen.picture = await jpeg(try await picture(of: window.id))
        return screen
    }

    /// The text in the picture, for a model that takes no pictures.
    static func withText(_ screen: ScreenContent) async -> ScreenContent {
        var screen = screen
        if let picture = screen.picture { screen.text = await text(in: picture) }
        screen.picture = nil
        return screen
    }

    /// The first normal window that is not Vox's own. The list goes from front to back.
    private static func frontWindow() -> (id: CGWindowID, pid: pid_t, app: String, title: String)? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for window in windows {
            guard window[kCGWindowLayer as String] as? Int == 0, let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  window[kCGWindowAlpha as String] as? Double ?? 1 > 0, let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }), bounds.width > 150, bounds.height > 100 else { continue }
            return (id, pid, window[kCGWindowOwnerName as String] as? String ?? "", window[kCGWindowName as String] as? String ?? "")
        }
        return nil
    }

    /// Off the main thread, because an app that hangs would hold up the answer. Password fields give nothing.
    @concurrent private static func selection(in pid: pid_t) async -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var focused: CFTypeRef?, text: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success, let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.3)
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &text) == .success,
              let selected = (text as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !selected.isEmpty else { return nil }
        return selected
    }

    private static func picture(of id: CGWindowID) async throws -> CGImage {
        guard let window = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true).windows.first(where: { $0.windowID == id }) else { throw Failure.noWindow }
        let filter = SCContentFilter(desktopIndependentWindow: window), settings = SCStreamConfiguration()
        settings.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
        settings.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
        settings.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings)
    }

    /// Models shrink anything larger than this, so sending more only takes longer.
    @concurrent private static func jpeg(_ image: CGImage) async -> Data? {
        let scale = min(1, 1_568 / CGFloat(max(image.width, image.height)))
        let width = Int(CGFloat(image.width) * scale), height = Int(CGFloat(image.height) * scale)
        guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        canvas.interpolationQuality = .high
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return canvas.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .jpeg, properties: [.compressionFactor: 0.8]) }
    }

    /// macOS prepares text recognition when an app first uses it, which can take half a minute. Do it early if it will be needed.
    static func warmUp() async {
        let canvas = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        if let image = canvas?.makeImage(), let picture = await jpeg(image) { _ = await text(in: picture) }
    }

    @concurrent private static func text(in picture: Data) async -> String? {
        let request = VNRecognizeTextRequest()
        // Detecting the language took up to a minute the first time. The Mac reads no other Indian script.
        request.recognitionLanguages = ["en-US", "hi-IN", "mr-IN"]
        try? VNImageRequestHandler(data: picture).perform([request])
        let lines = request.results?.compactMap { $0.topCandidates(1).first?.string } ?? []
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
