import Foundation

protocol PodcastService: Sendable {
    func fetchFeed(_ url: URL, etag: String?, lastModified: String?) async throws -> PodcastFetchResult
    func search(_ query: String, country: String) async throws -> [DirectoryPodcast]
    func top(_ genre: PodcastGenre, country: String) async throws -> [DirectoryPodcast]
    func feedURL(appleID: String) async throws -> URL
}
