import Foundation

enum PlaylistMove: CaseIterable, Identifiable, Sendable {
    case up, down, top, bottom

    var id: Self { self }

    var title: String {
        switch self {
        case .up: String(localized: "Premakni višje")
        case .down: String(localized: "Premakni nižje")
        case .top: String(localized: "Premakni na začetek")
        case .bottom: String(localized: "Premakni na konec")
        }
    }

    var symbol: String {
        switch self {
        case .up: "arrow.up"
        case .down: "arrow.down"
        case .top: "arrow.up.to.line"
        case .bottom: "arrow.down.to.line"
        }
    }

    /// The moves that change something for the item at `index`.
    static func available(at index: Int, count: Int) -> [PlaylistMove] {
        guard count > 1, (0..<count).contains(index) else { return [] }
        return allCases.filter { $0.destination(from: index, count: count) != index }
    }

    func destination(from index: Int, count: Int) -> Int {
        switch self {
        case .up: max(index - 1, 0)
        case .down: min(index + 1, count - 1)
        case .top: 0
        case .bottom: count - 1
        }
    }
}
