import AVFoundation
import Foundation

extension PlaybackFixture {
    /// Strength of one frequency and of the whole sound, measured with a window over the given samples.
    nonisolated static func level(of frequency: Double, in samples: ArraySlice<Float>, rate: Double) -> Double {
        var real = 0.0
        var imaginary = 0.0
        for (index, sample) in samples.enumerated() {
            let window = 0.5 - 0.5 * cos(2 * .pi * Double(index) / Double(samples.count))
            let angle = 2 * .pi * frequency * Double(index) / rate
            real += Double(sample) * window * cos(angle)
            imaginary += Double(sample) * window * sin(angle)
        }
        return 4 * (real * real + imaginary * imaginary).squareRoot() / Double(samples.count)
    }

    nonisolated static func rootMeanSquare(_ samples: ArraySlice<Float>) -> Double {
        (samples.reduce(0) { $0 + Double($1) * Double($1) } / Double(samples.count)).squareRoot()
    }
}
