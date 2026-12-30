import SwiftUI

/// Ways into the imported files: groups made from tags, the listener's own folders and folders played in place.
struct FilesBrowseSection: View {
    let focus: AccessibilityFocusState<String?>.Binding
    let open: (FilesDestination, String) -> Void
    let rename: (String) -> Void
    @Environment(Library.self) private var library

    static func rowID(folder: String) -> String { "browse:folder:\(folder)" }

    static func rowIDs(_ library: Library) -> [String] {
        ["browse:folders", "browse:all", "browse:books", "browse:albums", "browse:artists"] + library.fileFolders.map(rowID)
    }

    var body: some View {
        let tracks = library.tracks
        let folders = library.fileFolders
        let books = FileScope.audiobooks.tracks(in: tracks).count
        let albums = Set(tracks.compactMap(FileAlbum.ID.init)).count
        let artists = Set(tracks.compactMap(\.tags?.artist)).count
        Section("Brskaj") {
            row("Mape brez kopiranja", "externaldrive", detail: String(localized: "Na iPhonu, v oblaku ali na strežniku"), id: "browse:folders", .folders)
            if !folders.isEmpty {
                row("Vsi posnetki", "music.note", count: tracks.count, id: "browse:all", .list(.all))
            }
            if books > 0 { row("Zvočne knjige", "book", count: books, id: "browse:books", .list(.audiobooks)) }
            if albums > 0 { row("Albumi", "square.stack", count: albums, id: "browse:albums", .albums) }
            if artists > 0 { row("Izvajalci", "person", count: artists, id: "browse:artists", .artists) }
        }
        if !folders.isEmpty {
            Section("Tvoje mape") {
                ForEach(folders, id: \.self) { folder in
                    let count = FileScope.folder(folder).tracks(in: tracks).count
                    OpenRow(title: folder, symbol: "folder", detail: Self.detail(count)) {
                        open(.list(.folder(folder)), Self.rowID(folder: folder))
                    }
                    .accessibilityFocused(focus, equals: Self.rowID(folder: folder))
                    .id(Self.rowID(folder: folder))
                    .contextMenu { actions(folder) }
                    .accessibilityActions { actions(folder) }
                }
            }
        }
    }

    @ViewBuilder private func actions(_ folder: String) -> some View {
        Button("Preimenuj mapo", systemImage: "pencil") { rename(folder) }
        Button("Razpusti mapo, posnetki ostanejo", systemImage: "folder.badge.minus") {
            library.moveFiles(Set(library.tracks.filter { $0.folder == folder }.map(\.id)), to: nil)
            focus.wrappedValue = "browse:folders"
            library.announce(String(localized: "Mapa je razpuščena"))
        }
    }

    private func row(
        _ title: LocalizedStringResource, _ symbol: String, detail: String = "", count: Int? = nil,
        id: String, _ destination: FilesDestination
    ) -> some View {
        OpenRow(title: String(localized: title), symbol: symbol, detail: count.map(Self.detail) ?? detail) { open(destination, id) }
            .accessibilityFocused(focus, equals: id)
            .id(id)
    }

    private static func detail(_ count: Int) -> String { String(localized: "Število: \(count)") }
}
