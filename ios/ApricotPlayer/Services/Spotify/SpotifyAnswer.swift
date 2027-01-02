import Foundation

/// The parts of the answers of Spotify Web API that the app uses.
struct SpotifyAnswer: Decodable {
    /// An object, or an entry that holds one together with the time it was added or played.
    struct Entry: Decodable {
        var object: Object?

        private enum CodingKeys: String, CodingKey { case type, item, track, album, show, episode }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            if values.contains(.type) {
                object = try? Object(from: decoder)
            } else {
                object = [.item, .track, .album, .show, .episode].lazy
                    .compactMap { try? values.decodeIfPresent(Object.self, forKey: $0) }.first
            }
        }
    }

    struct Object: Decodable {
        var type: String?
        var id: String?
        var name: String?
        var artists: [Name]?
        var album: Parent?
        var show: Parent?
        var images: [Picture]?
        var publisher: String?
        var owner: Owner?
        var collaborative: Bool?
        var durationMs: Double?
        var totalTracks: Int?
        var totalEpisodes: Int?
        /// Of a playlist.
        var items: Total?
    }

    struct Name: Decodable { var name: String? }
    struct Parent: Decodable {
        var name: String?
        var images: [Picture]?
    }
    struct Picture: Decodable {
        var url: String?
        var width: Int?
    }
    struct Owner: Decodable {
        var id: String?
        var displayName: String?
    }
    struct Total: Decodable { var total: Int? }

    struct List: Decodable {
        var items: [Entry?]?
        var next: String?

        var objects: [SpotifyItem] { (items ?? []).compactMap { $0?.object.flatMap(SpotifyItem.init) } }
    }

    struct Device: Decodable {
        var id: String?
        var name: String?
        var type: String?
        var isActive: Bool?
        var isRestricted: Bool?
    }

    struct State: Decodable {
        struct Actions: Decodable { var disallows: [String: Bool]? }
        var device: Device?
        var item: Object?
        var progressMs: Double?
        var isPlaying: Bool?
        var shuffleState: Bool?
        var repeatState: String?
        var actions: Actions?
    }

    struct Failure: Decodable {
        struct Body: Decodable {
            var message: String?
            var reason: String?
        }
        var error: Body?
    }

    var items: [Entry?]?
    var next: String?
    var tracks: List?
    var artists: List?
    var albums: List?
    var playlists: List?
    var shows: List?
    var episodes: List?
    var queue: [Entry?]?
    var devices: [Device]?

    /// The pages of a search, in the order they are shown.
    var lists: [List] { [tracks, artists, albums, playlists, shows, episodes].compactMap(\.self) }
}

extension SpotifyItem {
    init?(_ object: SpotifyAnswer.Object) {
        // Files that the user added to Spotify have no key and cannot be played from here.
        guard let kind = object.type.flatMap(Kind.init), let key = object.id,
              key.wholeMatch(of: /[A-Za-z0-9]{10,40}/) != nil, let name = object.name, !name.isEmpty else { return nil }
        self.init(kind: kind, key: key, title: name)
        let artists = (object.artists ?? []).compactMap(\.name)
        author = switch kind {
        case .playlist: object.owner?.displayName ?? ""
        case .show: object.publisher ?? ""
        case .episode: object.show?.name ?? ""
        default: artists.joined(separator: ", ")
        }
        ownerID = object.owner?.id ?? ""
        isCollaborative = object.collaborative ?? false
        seconds = object.durationMs.map { $0 / 1000 }
        count = switch kind {
        case .album: object.totalTracks
        case .show: object.totalEpisodes
        case .playlist: object.items?.total
        default: nil
        }
        // Widest first.
        let images = object.images ?? object.album?.images ?? object.show?.images ?? []
        let picture = images.last { ($0.width ?? 0) >= 300 } ?? images.first
        artwork = picture?.url.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
    }
}
