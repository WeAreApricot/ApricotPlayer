import Foundation

enum VaultCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case movies, shows

    var id: Self { self }

    /// The heading above the newest titles on the AudioVault home page.
    var recentSection: String {
        switch self {
        case .movies: "recent movies"
        case .shows: "recent shows"
        }
    }
}
