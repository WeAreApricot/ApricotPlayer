import SwiftUI

/// The screens behind the rows of Settings.
enum SettingsPage: String, Hashable {
    case playback, sound, music, podcasts, notices, shortcuts, siri, sync, backup, storage, erase, diagnostics, licenses

    var title: LocalizedStringResource {
        switch self {
        case .playback: "Skoki, hitrost in nadaljevanje"
        case .sound: "Zvok in izenačevalnik"
        case .music: "Glasba in predogled"
        case .podcasts: "Podkasti in samodejni prenosi"
        case .notices: "Sistemska obvestila"
        case .shortcuts: "Bližnjice na začetnem zaslonu"
        case .siri: "Siri, Bližnjice in pripomočki"
        case .sync: "Sinhronizacija"
        case .backup: "Varnostna kopija"
        case .storage: "Prostor"
        case .erase: "Izbriši vse podatke"
        case .diagnostics: "Diagnostika"
        case .licenses: "Licence"
        }
    }

    var symbol: String {
        switch self {
        case .playback: "goforward"
        case .sound: "slider.vertical.3"
        case .music: "music.note"
        case .podcasts: "mic"
        case .notices: "bell"
        case .shortcuts: "pin"
        case .siri: "square.on.square"
        case .sync: "arrow.triangle.2.circlepath"
        case .backup: "externaldrive"
        case .storage: "internaldrive"
        case .erase: "trash"
        case .diagnostics: "stethoscope"
        case .licenses: "doc.text"
        }
    }

    @MainActor @ViewBuilder var screen: some View {
        switch self {
        case .playback: PlaybackSettingsView()
        case .sound: SoundSettingsView()
        case .music: MusicSettingsView()
        case .podcasts: PodcastSettingsView()
        case .notices: NoticeSettingsView()
        case .shortcuts: HomeShortcutsView()
        case .siri: SystemIntegrationView()
        case .sync: SyncView()
        case .backup: BackupView()
        case .storage: StorageView()
        case .erase: EraseDataView()
        case .diagnostics: DiagnosticsView()
        case .licenses: LicensesView()
        }
    }
}
