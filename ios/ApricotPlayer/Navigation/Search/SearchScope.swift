import Foundation

enum SearchScope: CaseIterable, Identifiable {
    case everywhere, library, podcasts, broadcasts, audioVault

    var id: Self { self }

    var name: LocalizedStringResource {
        switch self {
        case .everywhere: "Povsod"
        case .library: "Samo v mojih vsebinah"
        case .podcasts: "Podkasti"
        case .broadcasts: "Radio in IPTV"
        case .audioVault: "AudioVault"
        }
    }

    var sections: [SearchSection] {
        switch self {
        case .everywhere: SearchSection.allCases
        case .library: SearchSection.allCases.filter { !$0.isOnline }
        case .podcasts: [.feeds, .episodes, .onlinePodcasts]
        case .broadcasts: [.stations, .channels, .onlineStations]
        case .audioVault: [.onlineVault]
        }
    }
}
