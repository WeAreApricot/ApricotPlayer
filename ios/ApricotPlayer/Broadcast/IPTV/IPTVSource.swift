import Foundation

/// The saved, public part of a source. Everything private is in `IPTVSecret`.
struct IPTVSource: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id = UUID().uuidString.lowercased()
    var name: String
    var kind: IPTVSourceKind
}
