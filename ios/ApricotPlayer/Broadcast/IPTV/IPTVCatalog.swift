import Foundation

struct IPTVCatalog: Codable, Sendable {
    var date: Date
    var channels: [IPTVChannel]
}
