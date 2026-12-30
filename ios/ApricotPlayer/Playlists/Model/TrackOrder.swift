import Foundation

/// An order known from the tracks alone. Tracks without a duration come last.
enum TrackOrder: String, CaseIterable, Codable, Identifiable, Sendable {
    case title, titleDescending, author, shortest, longest

    var id: Self { self }

    var name: String {
        switch self {
        case .title: "Naslov, od A do Ž"
        case .titleDescending: "Naslov, od Ž do A"
        case .author: "Avtor ali vir"
        case .shortest: "Najkrajši najprej"
        case .longest: "Najdaljši najprej"
        }
    }

    /// Equal items keep the order they had.
    func sorted<Item>(_ items: [Item], track: (Item) -> Track) -> [Item] {
        items.enumerated().sorted { left, right in
            switch compare(track(left.element), track(right.element)) {
            case .orderedAscending: true
            case .orderedDescending: false
            case .orderedSame: left.offset < right.offset
            }
        }.map(\.element)
    }

    private func compare(_ left: Track, _ right: Track) -> ComparisonResult {
        switch self {
        case .title: left.title.localizedStandardCompare(right.title)
        case .titleDescending: right.title.localizedStandardCompare(left.title)
        case .author: left.subtitle.localizedStandardCompare(right.subtitle)
        case .shortest: compare(left.duration ?? .infinity, right.duration ?? .infinity)
        case .longest: compare(right.duration ?? -.infinity, left.duration ?? -.infinity)
        }
    }

    private func compare(_ left: Double, _ right: Double) -> ComparisonResult {
        left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
    }
}
