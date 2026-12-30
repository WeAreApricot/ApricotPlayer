import Foundation

/// A movie or a TV season in the AudioVault catalog.
struct VaultTitle: Identifiable, Hashable, Codable, Sendable {
    /// The number AudioVault uses in its download address.
    let number: String
    let name: String
    let category: VaultCategory

    var id: String { number }

    var downloadURL: URL {
        VaultAddress.base.appending(path: "download/\(number)")
    }

    /// The official catalog page that lists this title.
    var sourceURL: URL {
        VaultAddress.catalog(category, query: name)
    }
}
