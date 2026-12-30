import Foundation

struct AudioEffects: Equatable, Sendable {
    static let frequencies: [Double] = [25, 40, 63, 100, 160, 250, 400, 630, 1_000, 1_600, 2_500, 4_000, 6_300, 10_000, 16_000]
    static let gainRange = -12.0...12.0
    static let tempoRange = 0.5...2.0
    static let pitchRange = -12.0...12.0

    var gains = [Double](repeating: 0, count: frequencies.count)
    var tempo = 1.0
    var semitones = 0.0
    var preventsClipping = true

    var changesEqualizer: Bool { gains.contains { $0 != 0 } }
    var changesTiming: Bool { abs(tempo - 1) > 0.001 || abs(semitones) > 0.001 }
    var isNeutral: Bool { !changesEqualizer && !changesTiming }

    /// Lowers the whole signal by the largest boost, so a boosted band keeps its headroom.
    var preamp: Double {
        preventsClipping ? -max(0, gains.max() ?? 0) : 0
    }
}
