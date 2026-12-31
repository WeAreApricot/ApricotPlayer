import CryptoKit
import Foundation
import Observation

/// Ten positions for each item, reached with one command.
@MainActor
@Observable
final class QuickPositions {
    static let slots = 1...10
    private static let key = "playback.quickPositions"

    /// Items by a digest, because an identifier can be a private address.
    private var items: [String: [String: Double]]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        items = Self.load(from: defaults)
    }

    /// Call after a backup replaced the saved positions.
    func reload() { items = Self.load(from: defaults) }

    private static func load(from defaults: UserDefaults) -> [String: [String: Double]] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: [String: Double]].self, from: $0) } ?? [:]
    }

    subscript(slot: Int, track: Track) -> Double? {
        get {
            guard let seconds = items[Self.digest(track)]?[String(slot)], seconds.isFinite, seconds >= 0 else { return nil }
            return seconds
        }
        set {
            guard Self.slots.contains(slot) else { return }
            let key = Self.digest(track)
            var positions = items[key] ?? [:]
            positions[String(slot)] = newValue
            items[key] = positions.isEmpty ? nil : positions
            if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: Self.key) }
        }
    }

    private static func digest(_ track: Track) -> String {
        SHA256.hash(data: Data(track.id.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}
