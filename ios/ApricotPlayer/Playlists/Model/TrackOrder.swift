import Foundation

/// An order known from the tracks alone. Tracks without the needed fact come last.
enum TrackOrder: String, CaseIterable, Codable, Identifiable, Sendable {
    case title, titleDescending, author, shortest, longest

    var id: Self { self }

    var name: String {
        switch self {
        case .title: String(localized: "Naslov, od A do Ž")
        case .titleDescending: String(localized: "Naslov, od Ž do A")
        case .author: String(localized: "Avtor ali vir")
        case .shortest: String(localized: "Najkrajši najprej")
        case .longest: String(localized: "Najdaljši najprej")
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
        case .author: compareAuthors(author(left), author(right))
        case .shortest: compare(left.duration ?? .infinity, right.duration ?? .infinity)
        case .longest: compare(right.duration ?? -.infinity, left.duration ?? -.infinity)
        }
    }

    private func author(_ track: Track) -> String { track.tags?.artist ?? track.subtitle }

    private func compareAuthors(_ left: String, _ right: String) -> ComparisonResult {
        if left.isEmpty || right.isEmpty {
            return left.isEmpty == right.isEmpty ? .orderedSame : left.isEmpty ? .orderedDescending : .orderedAscending
        }
        return left.localizedStandardCompare(right)
    }

    private func compare(_ left: Double, _ right: Double) -> ComparisonResult {
        left == right ? .orderedSame : left < right ? .orderedAscending : .orderedDescending
    }
}
