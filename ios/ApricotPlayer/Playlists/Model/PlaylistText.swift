import Foundation

/// Playlist facts. The string catalog holds the number forms of every language.
enum PlaylistText {
    static func tracks(_ count: Int) -> String { String(localized: "\(count) posnetkov") }

    /// How many tracks there are and how long they last, when that is known.
    static func summary(_ tracks: [Track]) -> String {
        let durations = tracks.compactMap(\.duration).filter { $0.isFinite && $0 > 0 }
        let total = durations.reduce(0, +)
        guard total >= 60, total < 1e9 else { return self.tracks(tracks.count) }
        let text = Duration.seconds(total).formatted(.units(allowed: [.hours, .minutes], width: .wide))
        let isComplete = durations.count == tracks.count
        let count = self.tracks(tracks.count)
        return isComplete ? String(localized: "\(count), \(text)") : String(localized: "\(count), najmanj \(text)")
    }

    static func moved(to index: Int, of count: Int) -> String {
        String(localized: "Premaknjeno na mesto \(index + 1) od \(count)")
    }
}
