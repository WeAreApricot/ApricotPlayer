import Foundation

/// The list of episodes of one title, as its screen shows it.
enum VaultEpisodes: Equatable {
    case loading, single
    case ready(VaultPackage)
    case failed(VaultError)
}
