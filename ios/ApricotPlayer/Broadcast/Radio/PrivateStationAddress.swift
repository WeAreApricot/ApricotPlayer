import Foundation

struct PrivateStationAddress: Codable {
    var typed: String
    var stream: URL
    /// The listener confirmed HTTP for this station and its server.
    var allowsHTTP: Bool?
}
