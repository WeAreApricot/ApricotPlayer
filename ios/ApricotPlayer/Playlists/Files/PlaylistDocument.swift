import SwiftUI
import UniformTypeIdentifiers

/// Hands an exported playlist to the system's save screen.
struct PlaylistDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.m3uPlaylist, .json]

    let export: PlaylistExport

    init(_ export: PlaylistExport) {
        self.export = export
    }

    /// Import goes through `PlaylistImport`, which also reads the older formats.
    init(configuration: ReadConfiguration) throws {
        throw PlaylistFileError.unknownFormat
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: export.data)
    }
}
