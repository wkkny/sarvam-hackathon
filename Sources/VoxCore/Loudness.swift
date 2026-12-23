import Foundation

/// Decides on the Mac whether a recording contains speech.
///
/// Sarvam can invent words for silence: a silent clip came back as "Yes." on 23 Dec. That could approve
/// an agent's question, so silent recordings must never reach routing or an agent.
public enum Loudness {
    /// Speech is louder than a quiet room, and rises and falls. Steady noise does not.
    static let minimumLevel = -50.0
    static let minimumRange = 10.0

    public static func hasSpeech(_ pcm: Data) -> Bool {
        let levels = levels(pcm).sorted()
        guard levels.count >= 8 else { return false }
        let loud = levels[Int(Double(levels.count - 1) * 0.92)]
        let quiet = levels[Int(Double(levels.count - 1) * 0.1)]
        return loud > minimumLevel && loud - quiet >= minimumRange
    }

    /// Level of each 20 ms frame, in dB below full scale.
    static func levels(_ pcm: Data) -> [Double] {
        pcm.withUnsafeBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            let frame = Transcriber.sampleRate / 50
            return stride(from: 0, to: samples.count - frame + 1, by: frame).map { start in
                level(samples[start..<(start + frame)])
            }
        }
    }

    /// Average level of 16-bit samples, in dB below full scale.
    public static func level(_ samples: some Collection<Int16>) -> Double {
        guard !samples.isEmpty else { return -96 }
        let power = samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count)
        return max(-96, 10 * log10(max(power, 1e-9) / (32768 * 32768)))
    }
}
