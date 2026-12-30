import AppIntents

/// The sections an intent can open. Kept apart from `Destination`, because Shortcuts remembers these names.
enum AppSection: String, AppEnum {
    case listen, library, downloads, search
    case newEpisodes, podcasts, radio, television, audioVault
    case playlists, smart, later, favorites, bookmarks, unfinished, history, files, notices, queue, tools, sync, settings

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Razdelek"
    static let caseDisplayRepresentations: [AppSection: DisplayRepresentation] = [
        .listen: "Poslušaj",
        .library: "Knjižnica",
        .downloads: "Prenosi",
        .search: "Iskanje",
        .newEpisodes: "Nove epizode",
        .podcasts: "Podkasti",
        .radio: "Radio",
        .television: "IPTV",
        .audioVault: "AudioVault",
        .playlists: "Seznami predvajanja",
        .smart: "Pametni seznami",
        .later: "Poslušaj pozneje",
        .favorites: "Priljubljene",
        .bookmarks: "Zaznamki",
        .unfinished: "Nedokončano",
        .history: "Zgodovina",
        .files: "Datoteke",
        .notices: "Obvestila",
        .queue: "Čakalna vrsta",
        .tools: "Orodja",
        .sync: "Sinhronizacija",
        .settings: "Nastavitve",
    ]

    /// The screen inside Library. The four tabs have none.
    var destination: Destination? { Destination(rawValue: rawValue) }
}
