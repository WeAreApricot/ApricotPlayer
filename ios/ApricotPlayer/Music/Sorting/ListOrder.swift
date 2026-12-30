import Foundation

/// How a list is shown. It changes neither the list itself nor the order it is synced in.
enum ListOrder: String, CaseIterable, Codable, Identifiable, Sendable {
    case original, slowest, fastest, title, titleDescending, author, newest, oldest, shortest, longest

    var id: Self { self }
    var isByTempo: Bool { self == .slowest || self == .fastest }
    var isByDate: Bool { self == .newest || self == .oldest }

    var name: String {
        switch self {
        case .original: String(localized: "Prvotni vrstni red")
        case .slowest: String(localized: "Tempo, najprej najpočasnejši")
        case .fastest: String(localized: "Tempo, najprej najhitrejši")
        case .newest: String(localized: "Dodano na napravo, najprej najnovejše")
        case .oldest: String(localized: "Dodano na napravo, najprej najstarejše")
        case .title, .titleDescending, .author, .shortest, .longest: trackOrder?.name ?? ""
        }
    }

    private var trackOrder: TrackOrder? { TrackOrder(rawValue: rawValue) }

    /// Equal items keep their places. Items without the needed fact come last in both directions.
    func sorted<Item>(_ items: [Item], tempos: [Track.ID: SongTempo], added: [Track.ID: Date], track: (Item) -> Track) -> [Item] {
        switch self {
        case .original: items
        case .slowest: Self.sorted(items) { tempos[track($0).id]?.bpm }
        case .fastest: Self.sorted(items) { tempos[track($0).id].map { -$0.bpm } }
        case .newest: Self.sorted(items) { added[track($0).id].map { -$0.timeIntervalSinceReferenceDate } }
        case .oldest: Self.sorted(items) { added[track($0).id]?.timeIntervalSinceReferenceDate }
        case .title, .titleDescending, .author, .shortest, .longest: trackOrder?.sorted(items, track: track) ?? items
        }
    }

    private static func sorted<Item>(_ items: [Item], by key: (Item) -> Double?) -> [Item] {
        items.enumerated().map { (key: key($0.element) ?? .infinity, offset: $0.offset, item: $0.element) }
            .sorted { ($0.key, $0.offset) < ($1.key, $1.offset) }
            .map(\.item)
    }
}
