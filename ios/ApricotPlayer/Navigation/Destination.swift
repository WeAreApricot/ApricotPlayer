import SwiftUI

enum Destination: String, CaseIterable, Identifiable, Codable {
    case files, favorites, later, playlists, smart, bookmarks, history, podcasts, radio, television, audioVault, queue, tools, sync, settings, unfinished
    var id: String { rawValue }
    var name: LocalizedStringResource {
        switch self {
        case .files: "Datoteke"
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
        case .queue: "Čakalna vrsta"
        case .tools: "Orodja"
        case .sync: "Sinhronizacija"
        case .settings: "Nastavitve"
        case .unfinished: "Nedokončano"
        }
    }

    var symbol: String {
        switch self {
        case .files: "folder"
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
        case .queue: "list.bullet"
        case .tools: "waveform.badge.mic"
        case .sync: "arrow.triangle.2.circlepath"
        case .settings: "gearshape"
        case .unfinished: "circle.lefthalf.filled"
        }
    }

    @MainActor @ViewBuilder var screen: some View {
        switch self {
        case .podcasts: PodcastsView()
        case .radio: RadioView()
        case .television: IPTVView()
        case .audioVault: AudioVaultView()
        case .queue: QueueView()
        case .tools: ToolsView()
        case .sync: SyncView()
        case .settings: SettingsView()
        case .bookmarks: BookmarksView()
        case .playlists: PlaylistsView()
        case .smart: SmartListsView()
        default: TrackCollection(source: self)
        }
    }
}
