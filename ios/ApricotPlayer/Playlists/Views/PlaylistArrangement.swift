import Foundation

/// A one-time rearrangement of a playlist.
enum PlaylistArrangement: Hashable, Identifiable {
    case order(TrackOrder), reversed, shuffled

    static let all: [PlaylistArrangement] = TrackOrder.allCases.map { .order($0) } + [.reversed, .shuffled]

    var id: Self { self }

    var title: String {
        switch self {
        case .order(let order): order.name
        case .reversed: String(localized: "Obrni vrstni red")
        case .shuffled: String(localized: "Naključno premešaj")
        }
    }
}
