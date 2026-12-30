import Foundation

/// Finds the beat of one section of sound. The method and its limits follow the computer version.
enum TempoEstimator {
    static let sampleRate = 11_025.0
    private static let frame = 256
    private static let hop = 128
    private static let frameRate = sampleRate / Double(hop)

    /// The tempo of mono samples between -1 and 1, or `nil` when no beat is clear.
    static func tempo(of samples: [Float]) -> Double? {
        let envelope = onsetEnvelope(samples)
        guard !envelope.isEmpty, percentile(envelope, 0.95) >= 0.08,
              let found = candidate(in: envelope), found.correlation >= 0.12, found.contrast >= 0.035
        else { return nil }
        return found.bpm
    }

    /// Rises in loudness, in the whole sound and in the low part where drums and bass are.
    private static func onsetEnvelope(_ samples: [Float]) -> [Double] {
        guard Double(samples.count) >= sampleRate * 6 else { return [] }
        let full = samples.map { (Double($0) * 32_768).rounded() }
        var highPass = Biquad.highPass(35, sampleRate: sampleRate)
        var lowPass = Biquad.lowPass(250, sampleRate: sampleRate)
        let low = full.map { lowPass.process(highPass.process($0)).rounded() }
        return zip(flux(energies(full)), flux(energies(low))).map { full, low in
            max(full * 0.65, low * 0.85) + min(full, low) * 0.15
        }
    }

    private static func energies(_ samples: [Double]) -> [Double] {
        stride(from: 0, through: samples.count - frame, by: hop).map { start in
            var sum = 0.0
            for index in start..<(start + frame) { sum += abs(samples[index]) }
            return log1p(sum / Double(frame))
        }
    }

    private static func flux(_ energies: [Double]) -> [Double] {
        guard energies.count >= 3 else { return [] }
        var flux = [0.0, 0.0]
        for index in 2..<energies.count {
            flux.append(max(energies[index] - (energies[index - 1] + energies[index - 2]) / 2, 0))
        }
        let floor = median(flux)
        let strength = percentile(flux, 0.99) - floor
        guard strength >= 0.025 else { return Array(repeating: 0, count: flux.count) }
        let scale = max(1e-7, percentile(flux, 0.90) - floor, strength * 0.35)
        let normalized = flux.map { max(($0 - floor) / scale, 0) }
        var smoothed = normalized
        for index in 1..<(normalized.count - 1) {
            smoothed[index] = normalized[index - 1] * 0.2 + normalized[index] * 0.6 + normalized[index + 1] * 0.2
        }
        return smoothed
    }

    private static func candidate(in envelope: [Double]) -> (bpm: Double, correlation: Double, contrast: Double)? {
        let shortest = max(rounded(frameRate * 60 / 220), 2)
        let longest = min(envelope.count / 3, rounded(frameRate * 60 / 45))
        guard longest > shortest else { return nil }
        let scores = correlations(envelope, lags: shortest...longest)
        func score(_ lag: Int) -> Double? { scores.indices.contains(lag - shortest) ? scores[lag - shortest] : nil }
        func near(_ lag: Int) -> Double { (-1...1).reduce(0) { max($0, score(lag + $1) ?? 0) } }

        var lag = shortest
        var best = -Double.infinity
        for candidate in shortest...longest {
            let slower = candidate * 2 <= longest ? near(candidate * 2) : 0
            let half = rounded(Double(candidate) / 2)
            let faster = half >= shortest ? near(half) : 0
            let distance = log2(frameRate * 60 / Double(candidate) / 120) / 1.25
            let rank = scores[candidate - shortest] + slower * 0.28 + faster * 0.03 + exp(-0.5 * distance * distance) * 0.015
            // Of equal ranks the longer lag wins.
            if rank >= best { (lag, best) = (candidate, rank) }
        }
        let half = rounded(Double(lag) / 2)
        let faster = [half - 1, half, half + 1].compactMap { lag in score(lag).map { (lag: lag, score: $0) } }
        if let fastest = faster.max(by: { $0.score < $1.score }), fastest.score >= scores[lag - shortest] * 0.9 { lag = fastest.lag }

        let correlation = scores[lag - shortest]
        let others = scores.indices.filter { abs($0 + shortest - lag) > 2 }.map { scores[$0] }
        let previous = score(lag - 1) ?? correlation
        let next = score(lag + 1) ?? correlation
        let curvature = previous - 2 * correlation + next
        let offset = abs(curvature) < 1e-9 ? 0 : 0.5 * (previous - next) / curvature
        let refined = Double(lag) + min(max(offset, -0.5), 0.5)
        return (frameRate * 60 / refined, correlation, correlation - (others.isEmpty ? 0 : median(others)))
    }

    private static func correlations(_ envelope: [Double], lags: ClosedRange<Int>) -> [Double] {
        let mean = envelope.reduce(0, +) / Double(envelope.count)
        let centered = envelope.map { $0 - mean }
        return lags.map { lag in
            var product = 0.0, left = 0.0, right = 0.0
            for index in 0..<(centered.count - lag) {
                let (first, second) = (centered[index], centered[index + lag])
                product += first * second
                left += first * first
                right += second * second
            }
            let energy = (left * right).squareRoot()
            return energy > 1e-12 ? product / energy : 0
        }
    }

    private static func rounded(_ value: Double) -> Int { Int(value.rounded(.toNearestOrEven)) }

    private static func percentile(_ values: [Double], _ fraction: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.sorted()[rounded(Double(values.count - 1) * fraction)]
    }

    private static func median(_ values: [Double]) -> Double {
        let ordered = values.sorted()
        let middle = ordered.count / 2
        return ordered.count.isMultiple(of: 2) ? (ordered[middle - 1] + ordered[middle]) / 2 : ordered[middle]
    }
}
