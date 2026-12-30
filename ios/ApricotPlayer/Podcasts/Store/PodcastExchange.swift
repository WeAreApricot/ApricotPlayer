import Foundation

/// Parses and writes exchange files away from the main actor.
enum PodcastExchange {
    @concurrent
    static func decode(_ data: Data) async throws -> [PodcastFeed] {
        let first = data.first { ![0x20, 0x09, 0x0A, 0x0D, 0xEF, 0xBB, 0xBF].contains($0) }
        return first == UInt8(ascii: "[") ? try PodcastDesktopArchive.decode(data) : try PodcastOPML.parse(data)
    }

    @concurrent
    static func encode(_ feeds: [PodcastFeed], as format: PodcastExchangeFormat) async throws -> Data {
        switch format {
        case .opml: PodcastOPML.write(feeds)
        case .desktop: try PodcastDesktopArchive.encode(feeds)
        }
    }

    /// Reads a file chosen in the system picker.
    @concurrent
    static func read(_ url: URL) async throws -> Data {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= PodcastDesktopArchive.maximumBytes else { throw PodcastError.tooLarge }
        return try Data(contentsOf: url)
    }
}
