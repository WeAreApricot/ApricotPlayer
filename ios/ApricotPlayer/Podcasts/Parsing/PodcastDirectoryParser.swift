import Foundation

enum PodcastDirectoryParser {
    static func podcasts(_ data: Data, rankedBy ids: [String]? = nil) throws -> [DirectoryPodcast] {
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else { throw PodcastError.invalidResponse }
        var results = response.results
        if let ids {
            let ranks = Dictionary(ids.enumerated().map { ($0.element, $0.offset) }) { first, _ in first }
            results = results.compactMap { entry in
                entry.collectionId.flatMap { ranks[String($0)] }.map { (rank: $0, entry: entry) }
            }.sorted { $0.rank < $1.rank }.map(\.entry)
        }
        var known: Set<String> = []
        return results.compactMap { entry in
            guard let feed = PodcastURL.remote(entry.feedUrl), known.insert(PodcastURL.key(feed)).inserted else { return nil }
            return DirectoryPodcast(
                title: entry.collectionName ?? entry.trackName ?? feed.absoluteString,
                author: entry.artistName ?? "",
                genre: entry.primaryGenreName ?? "",
                episodeCount: entry.trackCount ?? 0,
                feedURL: feed,
                pageURL: PodcastURL.remote(entry.collectionViewUrl),
                artwork: PodcastURL.remote(entry.artworkUrl600 ?? entry.artworkUrl100)
            )
        }
    }

    static func rankedIDs(_ data: Data) throws -> [String] {
        guard let root = try? JSONDecoder().decode(PodcastJSONValue.self, from: data),
              case .object(let object) = root, case .object(let feed) = object["feed"] else { throw PodcastError.invalidResponse }
        // Apple sends one entry as an object instead of an array, and none at all for an empty list.
        let entries: [PodcastJSONValue] = switch feed["entry"] {
        case .array(let values): values
        case .some(let value): [value]
        case nil: []
        }
        return entries.compactMap { entry in
            guard case .object(let entry) = entry, case .object(let id) = entry["id"],
                  case .object(let attributes) = id["attributes"] else { return nil }
            return attributes["im:id"]?.string
        }
    }

    private struct Response: Decodable {
        var results: [Entry]
    }

    private struct Entry: Decodable {
        var collectionId: Int?
        var collectionName: String?
        var trackName: String?
        var artistName: String?
        var primaryGenreName: String?
        var trackCount: Int?
        var feedUrl: String?
        var collectionViewUrl: String?
        var artworkUrl600: String?
        var artworkUrl100: String?
    }
}
