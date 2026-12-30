import Foundation

extension Track.Kind {
    /// The kinds a rule can ask for, in the order they are offered.
    static let smartChoices: [Track.Kind] = [.file, .episode, .direct, .audioVault, .radio, .iptv]

    var smartName: String {
        switch self {
        case .file: "datoteka"
        case .direct: "spletna povezava"
        case .episode: "epizoda podkasta"
        case .radio: "radijska postaja"
        case .iptv: "kanal IPTV"
        case .audioVault: "vsebina AudioVault"
        }
    }
}
