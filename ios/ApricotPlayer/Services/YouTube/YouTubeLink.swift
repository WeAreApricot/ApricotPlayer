import Foundation

/// The video or playlist behind a YouTube address.
struct YouTubeLink: Equatable {
    var video: String?
    var playlist: String?

    init?(_ url: URL) {
        guard OnlineService.of(url) == .youtube else { return nil }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        let parts = url.pathComponents.dropFirst()
        let id: String? = if url.host()?.lowercased() == "youtu.be" {
            parts.first
        } else if ["shorts", "embed", "live"].contains(parts.first ?? "") {
            parts.dropFirst().first
        } else {
            parts.first == "watch" ? value("v") : nil
        }
        if let id, id.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil { video = id }
        if let list = value("list"), list.wholeMatch(of: /[A-Za-z0-9_-]{10,100}/) != nil { playlist = list }
        guard video != nil || parts.first == "playlist" && playlist != nil else { return nil }
    }
}
