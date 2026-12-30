import Foundation

enum PreviewSettings {
    static let key = "preview.seconds"
    static let range = 5...60
    static let standard = 15

    static func seconds(in defaults: UserDefaults = .standard) -> Int {
        let saved = defaults.object(forKey: key) as? Int ?? standard
        return min(max(saved, range.lowerBound), range.upperBound)
    }

    /// Where a random part of the given length starts. A short recording plays from its beginning.
    static func start(duration: Double, length: Double, using generator: inout some RandomNumberGenerator) -> Double {
        guard duration.isFinite, duration > length else { return 0 }
        return Double.random(in: 0...(duration - length), using: &generator)
    }
}
