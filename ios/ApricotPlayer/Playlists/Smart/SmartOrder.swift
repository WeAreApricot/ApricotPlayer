import Foundation

enum SmartOrder: String, CaseIterable, Codable, Identifiable, Sendable {
    case library, mostPlayed, thisMonth, leastPlayed, recentlyPlayed, random
    case title, titleDescending, author, shortest, longest
    case slowest, fastest, recentlyDownloaded

    var id: Self { self }

    var name: String {
        switch self {
        case .library: String(localized: "Kot v knjižnici")
        case .thisMonth: String(localized: "Najbolj poslušano ta mesec")
        case .mostPlayed: String(localized: "Najbolj predvajano najprej")
        case .leastPlayed: String(localized: "Najmanj predvajano najprej")
        case .recentlyPlayed: String(localized: "Nazadnje predvajano najprej")
        case .random: String(localized: "Naključno")
        case .slowest: ListOrder.slowest.name
        case .fastest: ListOrder.fastest.name
        case .recentlyDownloaded: String(localized: "Nazadnje preneseno najprej")
        case .title, .titleDescending, .author, .shortest, .longest: trackOrder?.name ?? ""
        }
    }

    /// The orders that need nothing but the tracks share one name and meaning
    /// with the playlist editor.
    private var trackOrder: TrackOrder? { TrackOrder(rawValue: rawValue) }

    func sorted(_ tracks: [Track], facts: SmartFacts, using generator: inout some RandomNumberGenerator) -> [Track] {
        switch self {
        case .library: tracks
        case .random: tracks.shuffled(using: &generator)
        case .thisMonth: sorted(tracks) { -(facts.monthCounts[$0.id] ?? 0) }
        case .mostPlayed: sorted(tracks) { -(facts.counts[$0.id] ?? 0) }
        case .leastPlayed: sorted(tracks) { facts.counts[$0.id] ?? 0 }
        case .recentlyPlayed: sorted(tracks) { facts.recency[$0.id] ?? .max }
        case .slowest: sorted(tracks) { facts.tempos[$0.id] ?? .infinity }
        case .fastest: sorted(tracks) { -(facts.tempos[$0.id] ?? -.infinity) }
        case .recentlyDownloaded: sorted(tracks) { facts.downloadAges[$0.id] ?? .infinity }
        case .title, .titleDescending, .author, .shortest, .longest: trackOrder?.sorted(tracks, track: \.self) ?? tracks
        }
    }

    private func sorted(_ tracks: [Track], by key: (Track) -> some Comparable) -> [Track] {
        tracks.enumerated().map { (offset: $0.offset, key: key($0.element), track: $0.element) }
            .sorted { ($0.key, $0.offset) < ($1.key, $1.offset) }
            .map(\.track)
    }
}
