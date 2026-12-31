import Foundation

enum SettingsCategory: String, CaseIterable {
    case general, playback, podcasts, data, about

    var title: LocalizedStringResource {
        switch self {
        case .general: "Splošno"
        case .playback: "Predvajanje"
        case .podcasts: "Podkasti in prenosi"
        case .data: "Podatki"
        case .about: "O aplikaciji"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .playback: "play.circle"
        case .podcasts: "mic"
        case .data: "externaldrive"
        case .about: "info.circle"
        }
    }

    var pages: [SettingsPage] {
        switch self {
        case .general: [.shortcuts, .siri]
        case .playback: [.playback, .sound, .music]
        case .podcasts: [.podcasts, .notices]
        case .data: [.sync, .backup, .storage, .erase]
        case .about: [.diagnostics, .licenses]
        }
    }
}
