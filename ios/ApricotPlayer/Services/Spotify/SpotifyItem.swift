import Foundation

/// Anything Spotify can list or play. It lives only in memory.
struct SpotifyItem: Identifiable, Hashable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case track, artist, album, playlist, show, episode

        var name: LocalizedStringResource {
            switch self {
            case .track: "Skladba"
            case .artist: "Izvajalec"
            case .album: "Album"
            case .playlist: "Seznam predvajanja"
            case .show: "Podkast"
            case .episode: "Epizoda"
            }
        }

        var plural: LocalizedStringResource {
            switch self {
            case .track: "Skladbe"
            case .artist: "Izvajalci"
            case .album: "Albumi"
            case .playlist: "Seznami predvajanja"
            case .show: "Podkasti"
            case .episode: "Epizode"
            }
        }

        var symbol: String {
            switch self {
            case .track: "music.note"
            case .artist: "music.mic"
            case .album: "square.stack"
            case .playlist: "music.note.list"
            case .show: "mic"
            case .episode: "waveform"
            }
        }
    }

    var kind: Kind
    var key: String
    var title: String
    /// Artists, the publisher or the owner of a playlist.
    var author = ""
    var ownerID = ""
    var isCollaborative = false
    var seconds: Double?
    var count: Int?
    var artwork: URL?

    var id: String { uri }
    var uri: String { "spotify:\(kind.rawValue):\(key)" }
    var link: URL { OnlineService.spotify.home.appending(path: kind.rawValue).appending(component: key) }
    /// Plays by itself; the others open a list.
    var isPlayable: Bool { kind == .track || kind == .episode }

    /// What VoiceOver reads after the title.
    var detail: String {
        var parts = [String(localized: kind.name)]
        if !author.isEmpty { parts.append(author) }
        if let count { parts.append(String(localized: "Število: \(count)")) }
        if let seconds, seconds > 0 { parts.append(PlaybackTime.spoken(seconds)) }
        return parts.joined(separator: ", ")
    }
}
