import Foundation

/// The audio files of a season package, known without downloading it.
struct VaultPackage: Codable, Equatable, Sendable {
    let number: VaultTitle.ID
    /// The length of the remote file. Another one means that AudioVault changed the package.
    let length: Int64
    /// Only files that iPhone can play, in the order for listening.
    let entries: [VaultArchiveEntry]
    /// Files in a format that iPhone cannot play.
    let skipped: Int

    init(number: VaultTitle.ID, length: Int64, entries: [VaultArchiveEntry]) throws {
        try VaultArchiveEntry.validate(entries)
        self.number = number
        self.length = length
        (self.entries, skipped) = try Self.audio(in: entries)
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
