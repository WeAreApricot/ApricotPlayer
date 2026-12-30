import Foundation

/// The file of a phone backup. It holds no passwords, private addresses or media files.
struct PhoneBackup: Codable, Sendable {
    private struct Header: Decodable {
        var format: String
        var version: Int
    }

    private static let format = "apricotplayer-iphone"
    private static let version = 1
    static let maximumSize = 200_000_000

    private(set) var format = Self.format
    private(set) var version = Self.version
    let date: Date
    let appVersion: String
    /// Private items that stayed on the phone.
    let omitted: Int
    let contents: PhoneContents

    init(_ contents: PhoneContents, date: Date = .now, appVersion: String = AppVersion.current) {
        (self.contents, omitted) = contents.withoutPrivateItems()
        self.date = date
        self.appVersion = appVersion
    }

    var fileName: String { "ApricotPlayer-\(date.formatted(.iso8601.year().month().day())).json" }

    @concurrent
    static func encode(_ contents: PhoneContents) async throws -> (backup: PhoneBackup, data: Data) {
        let backup = PhoneBackup(contents)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try (backup, encoder.encode(backup))
    }

    @concurrent
    static func read(_ url: URL) async throws -> PhoneBackup {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maximumSize { throw BackupError.tooLarge }
        return try decode(Data(contentsOf: url))
    }

    static func decode(_ data: Data) throws -> PhoneBackup {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data), header.format == format else { throw BackupError.notABackup }
        guard header.version <= version else { throw BackupError.newer }
        guard let backup = try? decoder.decode(PhoneBackup.self, from: data) else { throw BackupError.notABackup }
        return backup
    }
}
