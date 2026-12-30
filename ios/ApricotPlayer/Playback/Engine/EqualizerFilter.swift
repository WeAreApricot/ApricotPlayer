import Foundation

/// Coefficients of one peaking band, normalized so that a0 is 1.
struct EqualizerFilter: Equatable, Sendable {
    /// Octaves, the same as in exported recordings.
    static let bandwidth = 0.67
    static let flat = EqualizerFilter(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)

    var b0, b1, b2, a1, a2: Double

    private init(b0: Double, b1: Double, b2: Double, a1: Double, a2: Double) {
        self.b0 = b0
        self.b1 = b1
        self.b2 = b2
        self.a1 = a1
        self.a2 = a2
    }

    /// Only arithmetic, so the audio thread may call it. Bands above the recording's range stay flat.
    init(frequency: Double, gain: Double, sampleRate: Double) {
        guard sampleRate > 0 else {
            self = .flat
            return
        }
        let gain = frequency < sampleRate / 2 ? gain : 0
        let omega = 2 * Double.pi * min(frequency, sampleRate * 0.45) / sampleRate
        let sine = sin(omega)
        let alpha = sine * sinh(M_LN2 / 2 * Self.bandwidth * omega / sine)
        let amplitude = pow(10, gain / 40)
        let scale = 1 / (1 + alpha / amplitude)
        let middle = -2 * cos(omega) * scale
        self.init(
            b0: gain == 0 ? 1 : (1 + alpha * amplitude) * scale,
            b1: middle,
            b2: (1 - alpha * amplitude) * scale,
            a1: middle,
            a2: (1 - alpha / amplitude) * scale
        )
    }

    /// Equal numerator and denominator leave the sound unchanged.
    var isFlat: Bool { b0 == 1 && b1 == a1 && b2 == a2 }

    /// Moves towards another filter. Every point between two stable filters is stable too.
    mutating func approach(_ target: EqualizerFilter, by part: Double) {
        b0 += (target.b0 - b0) * part
        b1 += (target.b1 - b1) * part
        b2 += (target.b2 - b2) * part
        a1 += (target.a1 - a1) * part
        a2 += (target.a2 - a2) * part
    }

    func decibels(at frequency: Double, sampleRate: Double) -> Double {
        let omega = 2 * Double.pi * frequency / sampleRate
        let first = 2 * cos(omega)
        let second = 2 * cos(2 * omega)
        let top = b0 * b0 + b1 * b1 + b2 * b2 + (b0 * b1 + b1 * b2) * first + b0 * b2 * second
        let bottom = 1 + a1 * a1 + a2 * a2 + (a1 + a1 * a2) * first + a2 * second
        return 10 * log10(max(top, 1e-30) / max(bottom, 1e-30))
    }

    /// The largest boost of all bands together. Neighbouring bands overlap, so it can exceed the highest slider.
    static func peakBoost(of gains: [Double]) -> Double {
        guard gains.contains(where: { $0 > 0 }) else { return 0 }
        let sampleRate = 48_000.0
        let filters = zip(AudioEffects.frequencies, gains).map {
            EqualizerFilter(frequency: $0, gain: $1, sampleRate: sampleRate)
        }
        // Twelve points in each of the ten octaves from 20 Hz.
        return (0...120).reduce(0) { highest, step in
            let frequency = 20 * pow(2, Double(step) / 12)
            return max(highest, filters.reduce(0) { $0 + $1.decibels(at: frequency, sampleRate: sampleRate) })
        }
    }
}
