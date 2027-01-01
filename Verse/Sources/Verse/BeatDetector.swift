import Foundation

/// Turns raw audio into a 0...1 light level. Self-levelling, so quiet and loud songs both work.
final class BeatDetector {
    enum Style: String, CaseIterable, Identifiable {
        case beat, glow
        var id: String { rawValue }
        var title: String { self == .beat ? "Pulse on the beat" : "Smooth glow" }
    }

    var style: Style = .beat
    private(set) var beats = 0
    private(set) var level: Float = 0

    private static let hop = 512
    /// Caps flashing at about 3.5 per second, so fast hi-hats and rolls never strobe.
    private static let minBeatGap = 0.28

    private let hopTime: Double
    private let lowpass: Float
    private var lp1: Float = 0, lp2: Float = 0
    private var bassSum: Float = 0, fullSum: Float = 0, count = 0
    private var bassAverage: Float = 0, previousBass: Float = 0
    private var bassPeak: Float = 1e-4, fullPeak: Float = 1e-4
    private var envelope: Float = 0, smooth: Float = 0
    private var sinceBeat = 1.0

    init(sampleRate: Double) {
        hopTime = Double(Self.hop) / sampleRate
        lowpass = Float(1 - exp(-2 * Double.pi * 140 / sampleRate))
    }

    func process(_ sample: Float) {
        lp1 += lowpass * (sample - lp1)
        lp2 += lowpass * (lp1 - lp2)
        bassSum += lp2 * lp2
        fullSum += sample * sample
        count += 1
        if count == Self.hop { finishHop() }
    }

    private func finishHop() {
        let bass = sqrt(bassSum / Float(count)), full = sqrt(fullSum / Float(count))
        bassSum = 0; fullSum = 0; count = 0

        let peakDecay = decay(4)
        bassPeak = max(bass, bassPeak * peakDecay, 1e-4)
        fullPeak = max(full, fullPeak * peakDecay, 1e-4)

        sinceBeat += hopTime
        envelope *= decay(0.16)
        if bass > bassAverage * 1.35, bass > bassPeak * 0.4, bass > previousBass * 1.08,
           bass > 0.002, sinceBeat >= Self.minBeatGap {
            envelope = 1
            sinceBeat = 0
            beats += 1
        }
        previousBass = bass
        bassAverage += (bass - bassAverage) * (1 - decay(0.5))

        let loudness = full < 0.001 ? 0 : full / fullPeak
        smooth += (loudness - smooth) * (1 - decay(loudness > smooth ? 0.08 : 0.35))

        switch style {
        case .beat: level = min(1, 0.06 + 0.16 * smooth + 0.78 * envelope)
        case .glow: level = min(1, 0.05 + 0.95 * smooth * smooth)
        }
    }

    /// Per-hop multiplier for an exponential fall with the given time constant (seconds).
    private func decay(_ seconds: Double) -> Float { Float(exp(-hopTime / seconds)) }
}
