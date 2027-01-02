import SwiftUI

enum Destination: String, CaseIterable, Identifiable, Codable {
    case files, folders, favorites, later, playlists, smart, bookmarks, history, podcasts, radio, television, audioVault, queue, tools, sync, settings, unfinished, notices, newEpisodes, youtube, spotify, soundCloud, remote
    var id: String { rawValue }
    var name: LocalizedStringResource {
        switch self {
        case .files: "Datoteke"
        case .folders: "Mape brez kopiranja"
        case .favorites: "Priljubljene"
        case .later: "Poslušaj pozneje"
        case .playlists: "Seznami predvajanja"
        case .smart: "Pametni seznami"
        case .bookmarks: "Zaznamki"
        case .history: "Zgodovina"
        case .podcasts: "Podkasti"
        case .radio: "Radio"
        case .television: "IPTV"
        case .audioVault: "AudioVault"
        case .youtube: "YouTube"
        case .spotify: "Spotify"
        case .soundCloud: "SoundCloud"
        case .remote: "Daljinski upravljalnik"
        case .queue: "Čakalna vrsta"
        case .tools: "Orodja"
        case .sync: "Sinhronizacija"
        case .settings: "Nastavitve"
        case .unfinished: "Nedokončano"
        case .notices: "Obvestila"
        case .newEpisodes: "Nove epizode"
        }
    }

    var symbol: String {
        switch self {
        case .files: "folder"
        case .folders: "externaldrive"
        case .favorites: "heart"
        case .later: "clock"
        case .playlists: "music.note.list"
        case .smart: "wand.and.stars"
        case .bookmarks: "bookmark"
        case .history: "clock.arrow.circlepath"
        case .podcasts: "mic"
        case .radio: "radio"
        case .television: "tv"
        case .audioVault: "audiodescription"
        case .youtube: "play.rectangle"
        case .spotify: "music.note"
        case .soundCloud: "waveform"
        case .remote: "appletvremote.gen4"
        case .queue: "list.bullet"
        case .tools: "waveform.badge.mic"
        case .sync: "arrow.triangle.2.circlepath"
        case .settings: "gearshape"
        case .unfinished: "circle.lefthalf.filled"
        case .notices: "bell"
        case .newEpisodes: "sparkles"
        }
    }

    @MainActor @ViewBuilder var screen: some View {
        switch self {
        case .files: FileListView(scope: .main)
        case .folders: FoldersView()
        case .podcasts: PodcastsView()
        case .radio: RadioView()
        case .television: IPTVView()
        case .audioVault: AudioVaultView()
        case .youtube: if YouTubeAPI.shared == nil { ServiceView(service: .youtube) } else { YouTubeView() }
        case .spotify: if let account = ServiceAccount.spotify { SpotifyView(account: account) } else { ServiceView(service: .spotify) }
        case .soundCloud: ServiceView(service: .soundCloud)
        case .remote: DesktopRemoteView()
        case .queue: QueueView()
        case .tools: ToolsView()
        case .sync: SyncView()
        case .settings: SettingsView()
        case .bookmarks: BookmarksView()
        case .playlists: PlaylistsView()
        case .smart: SmartListsView()
        case .later: LaterView()
        case .notices: NoticesView()
        case .newEpisodes: PodcastNewEpisodesView(store: .shared)
        default: TrackCollection(source: self)
        }
    }
}
