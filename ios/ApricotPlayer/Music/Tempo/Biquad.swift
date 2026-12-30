import Foundation

/// A second-order filter without resonance.
struct Biquad {
    private let b0, b1, b2, a1, a2: Double
    private var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

    static func lowPass(_ frequency: Double, sampleRate: Double) -> Biquad {
        Biquad(frequency, sampleRate) { (1 - $0) / 2 } middle: { 1 - $0 }
    }

    static func highPass(_ frequency: Double, sampleRate: Double) -> Biquad {
        Biquad(frequency, sampleRate) { (1 + $0) / 2 } middle: { -(1 + $0) }
    }

    private init(_ frequency: Double, _ sampleRate: Double, outer: (Double) -> Double, middle: (Double) -> Double) {
        let angle = 2 * Double.pi * frequency / sampleRate
        let alpha = sin(angle) / 2.0.squareRoot()
        let scale = 1 + alpha
        b0 = outer(cos(angle)) / scale
        b1 = middle(cos(angle)) / scale
        b2 = b0
        a1 = -2 * cos(angle) / scale
        a2 = (1 - alpha) / scale
    }

    mutating func process(_ input: Double) -> Double {
        let output = b0 * input + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        (x2, x1) = (x1, input)
        (y2, y1) = (y1, output)
        return output
    }
}
