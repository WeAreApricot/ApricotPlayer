/// The listener's answer about HTTP for a source with a login. It belongs to
/// one server, so a changed address asks again.
struct HTTPAnswer: Codable, Equatable, Sendable {
    var server: String
    var isAllowed: Bool
}
