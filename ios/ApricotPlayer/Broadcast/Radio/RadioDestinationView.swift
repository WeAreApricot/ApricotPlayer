import SwiftUI

struct RadioDestinationView: View {
    let destination: RadioDestination

    var body: some View {
        switch destination {
        case .stations(let list): StationListView(list: list)
        case .directory(let directory, let isSurprise): RadioDirectoryView(directory: directory, isSurprise: isSurprise)
        case .surprise: RadioSurpriseView()
        case .myStations: MyStationsView()
        case .songs: SongHistoryView()
        case .filters(let list): RadioFiltersView(list: list)
        }
    }
}
