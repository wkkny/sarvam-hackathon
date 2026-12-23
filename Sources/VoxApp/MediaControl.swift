import Foundation
import VoxCore

/// Controls whatever is playing, in any app or browser tab, like the media keys do.
///
/// macOS has no public way to do this without the Accessibility permission. This is the private one, so it is looked
/// up when used, and Vox says so if a macOS update removes it. macOS does not say whether anything was playing.
enum MediaControl {
    private typealias Send = @convention(c) (UInt32, CFDictionary?) -> Bool

    private static let send: Send? = {
        guard let framework = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let symbol = dlsym(framework, "MRMediaRemoteSendCommand") else { return nil }
        return unsafeBitCast(symbol, to: Send.self)
    }()

    static func run(_ command: MediaCommand) -> Bool {
        let code: UInt32 = switch command {
        case .resume: 0
        case .pause: 1
        case .next: 4
        case .previous: 5
        }
        return send?(code, nil) ?? false
    }
}

extension MediaCommand {
    var title: String {
        switch self {
        case .resume: L("Playing")
        case .pause: L("Paused")
        case .next: L("Next track")
        case .previous: L("Previous track")
        }
    }

    /// For agents, which always get English.
    var englishTitle: String {
        switch self {
        case .resume: "Playing"
        case .pause: "Paused"
        case .next: "Next track"
        case .previous: "Previous track"
        }
    }
}
