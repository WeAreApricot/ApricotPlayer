import Foundation

/// A video, a channel or a playlist, with what its row shows.
struct YouTubeItem: Identifiable, Hashable, Sendable {
    enum Kind: String, CaseIterable, Sendable { case video, channel, playlist }

    var kind: Kind
    var key: String
    var title: String
    var channel = ""
    var channelID = ""
    var published: Date?
    var seconds: Double?
    var isLive = false
    /// The number of videos on a playlist.
    var count: Int?
    var artwork: URL?

    var id: String { "\(kind.rawValue):\(key)" }

    var symbol: String {
        switch kind {
        case .video: "play.rectangle"
        case .channel: "person.crop.rectangle"
        case .playlist: "music.note.list"
        }
    }

    var link: URL {
        let home = OnlineService.youtube.home
        return switch kind {
        case .video: home.appending(path: "watch").appending(queryItems: [.init(name: "v", value: key)])
        case .channel: home.appending(path: "channel").appending(component: key)
        case .playlist: home.appending(path: "playlist").appending(queryItems: [.init(name: "list", value: key)])
        }
    }

    /// What VoiceOver reads after the title.
    var detail: String {
        var parts: [String] = []
        switch kind {
        case .video: if isLive { parts.append(String(localized: "V živo")) }
        case .channel: parts.append(String(localized: "Kanal"))
        case .playlist: parts.append(String(localized: "Seznam predvajanja"))
        }
        if kind != .channel, !channel.isEmpty { parts.append(channel) }
        if let count { parts.append(String(localized: "Število: \(count)")) }
        if let seconds, seconds > 0, !isLive { parts.append(PlaybackTime.spoken(seconds)) }
        if let published { parts.append(published.formatted(.relative(presentation: .named))) }
        return parts.joined(separator: ", ")
    }
}
