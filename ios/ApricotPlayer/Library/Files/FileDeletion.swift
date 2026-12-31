import Foundation

/// Files waiting for a confirmation, with everything that would go with them.
@MainActor
struct FileDeletion: Identifiable {
    let id = UUID()
    let tracks: [Track]
    let hasPosition: Bool
    let bookmarkCount: Int

    init(_ tracks: [Track], library: Library) {
        self.tracks = tracks
        let ids = Set(tracks.map(\.id))
        hasPosition = ids.contains { (library.positions[$0] ?? 0) > 0 }
        bookmarkCount = library.bookmarks.count { ids.contains($0.track.id) }
    }

    var title: String {
        tracks.count == 1
            ? String(localized: "Izbrišem »\(tracks[0].title)« z iPhona?")
            : String(localized: "Izbrišem izbrane posnetke z iPhona? Število: \(tracks.count)")
    }

    var message: String {
        let marks: String
        switch (hasPosition, bookmarkCount) {
        case (false, 0): marks = String(localized: "Shranjenega položaja ali zaznamkov ni.")
        case (true, 0): marks = String(localized: "Izbrisan bo tudi shranjeni položaj.")
        case (false, let count): marks = String(localized: "Izbrisani bodo tudi zaznamki. Število: \(count).")
        case (true, let count): marks = String(localized: "Izbrisani bodo tudi shranjeni položaj in zaznamki. Število zaznamkov: \(count).")
        }
        return String(localized: "\(marks) Posnetek bo odstranjen s seznamov, iz zgodovine in vrste. Izvirnik zunaj aplikacije ostane. Brisanja ni mogoče razveljaviti.")
    }
}
