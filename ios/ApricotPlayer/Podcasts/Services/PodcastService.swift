import Foundation

protocol PodcastService: Sendable {
    func fetchFeed(_ url: URL, etag: String?, lastModified: String?, login: PodcastLogin?) async throws -> PodcastFetchResult
    func chapters(_ url: URL, duration: Double?) async throws -> [Chapter]
    func search(_ query: String, country: String) async throws -> [DirectoryPodcast]
    func top(_ genre: PodcastGenre, country: String) async throws -> [DirectoryPodcast]
    func feedURL(appleID: String) async throws -> URL
}
