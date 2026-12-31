import Foundation

extension Track.Kind {
    /// The kinds a rule can ask for, in the order they are offered.
    static let smartChoices: [Track.Kind] = [.file, .episode, .direct, .audioVault, .radio, .iptv]

    var smartName: String {
        switch self {
        case .file: String(localized: "datoteka")
        case .direct: String(localized: "spletna povezava")
        case .episode: String(localized: "epizoda podkasta")
        case .radio: String(localized: "radijska postaja")
        case .iptv: String(localized: "kanal IPTV")
        case .audioVault: String(localized: "vsebina AudioVault")
        }
    }
}
