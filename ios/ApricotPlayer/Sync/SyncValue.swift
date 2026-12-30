import Foundation

/// The part of a record both devices understand.
enum SyncValue: Codable, Equatable, Sendable {
    case item
    case position(Double)
    case bookmark(address: String, seconds: Double, name: String)
    case playlist([String])

    /// Ignores rounding: the desktop stores tenths of a second.
    static func same(_ first: SyncValue?, _ second: SyncValue?) -> Bool {
        switch (first, second) {
        case (.position(let a), .position(let b)):
            abs(a - b) < 1
        case (.bookmark(let a, let s, let n), .bookmark(let b, let t, let m)):
            a == b && abs(s - t) < 0.11 && n == m
        default:
            first == second
        }
    }

    var summary: String {
        switch self {
        case .item:
            String(localized: "Prisotno")
        case .position(let seconds):
            Self.time(seconds)
        case .bookmark(_, let seconds, let name):
            name.isEmpty ? Self.time(seconds) : "\(name), \(Self.time(seconds))"
        case .playlist(let addresses):
            String(localized: "Število vnosov: \(addresses.count)")
        }
    }

    private static func time(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded()).formatted(
            .units(allowed: [.hours, .minutes, .seconds], width: .wide)
        )
    }
}
