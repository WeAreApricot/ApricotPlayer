import Foundation
@testable import ApricotPlayer

/// Scripted network: every address returns its current document or error.
actor PodcastTestService: PodcastService {
    private var results: [URL: Result<PodcastFetchResult, PodcastError>] = [:]
    private var directoryFeed: URL?

    func set(_ url: URL, _ result: Result<PodcastFetchResult, PodcastError>) { results[url] = result }
    func setDirectoryFeed(_ url: URL) { directoryFeed = url }

    private(set) var logins: [PodcastLogin?] = []

    func fetchFeed(_ url: URL, etag: String?, lastModified: String?, login: PodcastLogin?) async throws -> PodcastFetchResult {
        logins.append(login)
        guard let result = results[url] else { throw PodcastError.offline }
        return try result.get()
    }

    func chapters(_ url: URL, duration: Double?) async throws -> [Chapter] { [] }
    func search(_ query: String, country: String) async throws -> [DirectoryPodcast] { [] }
    func top(_ genre: PodcastGenre, country: String) async throws -> [DirectoryPodcast] { [] }
    func feedURL(appleID: String) async throws -> URL {
        guard let directoryFeed else { throw PodcastError.noFeedForPodcast }
        return directoryFeed
    }
}
