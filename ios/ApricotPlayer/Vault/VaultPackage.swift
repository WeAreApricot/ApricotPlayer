import Foundation

/// The audio files of a season package, known without downloading it.
struct VaultPackage: Codable, Equatable, Sendable {
    let number: VaultTitle.ID
    /// The length of the remote file. Another one means that AudioVault changed the package.
    let length: Int64
    /// What the server calls this state of the file.
    let version: String?
    /// Only files that iPhone can play, in the order for listening.
    let entries: [VaultArchiveEntry]
    /// Files in a format that iPhone cannot play.
    let skipped: Int

    init(number: VaultTitle.ID, length: Int64, version: String? = nil, entries: [VaultArchiveEntry]) throws {
        try VaultArchiveEntry.validate(entries)
        let (playable, skipped) = try Self.audio(in: entries)
        for entry in playable {
            // Positions from the list are only trusted when they fit into the file.
            guard length > 0, entry.headerOffset < UInt64(length), entry.compressedSize < UInt64(length) - entry.headerOffset,
                  entry.method == 8 || (entry.method == 0 && entry.size == entry.compressedSize) else { throw VaultError.damagedPackage }
        }
        self.number = number
        self.length = length
        self.version = version
        self.entries = playable
        self.skipped = skipped
    }

    static func audio(in entries: [VaultArchiveEntry]) throws -> (playable: [VaultArchiveEntry], skipped: Int) {
        let audio = entries
            .filter { $0.isFolder == false && VaultAudioFormat.isAudio($0.parts.fileExtension) }
            .filter { $0.name.hasPrefix("__MACOSX/") == false }
            .sorted { isOrdered($0.name, $1.name) }
        guard audio.isEmpty == false else { throw VaultError.noEpisodes }
        let playable = audio.filter { VaultAudioFormat.isPlayable($0.parts.fileExtension) }
        guard playable.isEmpty == false else { throw VaultError.unsupportedAudio }
        return (playable, audio.count - playable.count)
    }

    private static func isOrdered(_ first: String, _ second: String) -> Bool {
        first.compare(second, options: [.numeric, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")) == .orderedAscending
    }
}

extension VaultArchiveEntry {
    var parts: (group: String, stem: String, fileExtension: String) {
        var folders = name.replacing("\\", with: "/").split(separator: "/").map(String.init)
        let file = (folders.popLast() ?? "") as NSString
        return (folders.last ?? "", file.deletingPathExtension, file.pathExtension.lowercased())
    }
}
