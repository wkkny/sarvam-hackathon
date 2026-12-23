import Foundation
import VoxCore

/// Who turns speech into text, and text into speech. Sarvam always works out commands and answers.
enum SpeechService: String {
    case sarvam, elevenLabs
    static let listenKey = "listensWith", speakKey = "speaksWith", voiceKey = "elevenLabsVoice"

    var title: String { self == .sarvam ? "Sarvam" : "ElevenLabs" }

    static func saved(_ key: String) -> SpeechService { UserDefaults.standard.string(forKey: key).flatMap(Self.init) ?? .sarvam }
}

/// The clients in use, from the user's keys and choices. Without an ElevenLabs key, everything goes to Sarvam.
struct SpeechClients {
    let sarvam: SarvamClient
    /// Kept, so its connection is used again.
    private let elevenLabsClient = KeyStore.elevenLabs.load().map { ElevenLabsClient(key: $0) }

    init(_ sarvam: SarvamClient) { self.sarvam = sarvam }

    private var elevenLabs: ElevenLabsClient? {
        var client = elevenLabsClient
        if let voice = UserDefaults.standard.string(forKey: SpeechService.voiceKey) { client?.voiceID = voice }
        return client
    }

    /// Connects early, while the user is still speaking.
    func warmUp() async {
        async let main: Void = sarvam.warmUp()
        if SpeechService.saved(SpeechService.speakKey) == .elevenLabs { await elevenLabsClient?.warmUp() }
        await main
    }

    var listener: any SpeechToText {
        if SpeechService.saved(SpeechService.listenKey) == .elevenLabs, let elevenLabs { elevenLabs } else { sarvam }
    }

    /// If ElevenLabs fails, such as when its credits run out, Sarvam's voice reads the answer.
    func speech(_ text: String, voice: Voice) -> AsyncThrowingStream<Data, any Error> {
        if SpeechService.saved(SpeechService.speakKey) == .elevenLabs, let elevenLabs { elevenLabs.speech(text, voice: voice, backup: sarvam) } else { sarvam.speech(text, voice: voice) }
    }
}
