import SwiftUI

struct RadioHubView: View {
    @State private var store = RadioStore.shared
    @State private var recorder = StreamRecorder.shared
    @State private var announcesSongs = RadioStore.shared.library.announcesSongs
    @State private var errorMessage: String?
    @Environment(Library.self) private var library

    private let personal: [RadioHubRow] = [
        .list(.favorites, "star"),
        RadioHubRow(id: "my-stations", title: String(localized: "Moje postaje"), symbol: "person.crop.square", destination: .myStations),
        .list(.recent, "clock.arrow.circlepath"),
        RadioHubRow(id: "songs", title: String(localized: "Zgodovina skladb"), symbol: "music.note.list", destination: .songs),
    ]
    private let catalog: [RadioHubRow] = [
        .list(.category(.all), "radio"),
        RadioHubRow(id: "surprise", title: String(localized: "Presenti me"), symbol: "dice", destination: .surprise),
        .list(.category(.mostPlayed), "chart.bar"),
        .list(.category(.trending), "chart.line.uptrend.xyaxis"),
        .list(.category(.mostVoted), "hand.thumbsup"),
        .list(.category(.recentClicks), "person.2"),
        .list(.category(.updated), "arrow.clockwise"),
    ]
    private let directories: [RadioHubRow] = [
        .directory(.countries, "globe"), .directory(.regions, "map"), .directory(.languages, "character.bubble"),
        .directory(.tags, "tag"), .directory(.codecs, "waveform"),
    ]
    private let filters = [
        RadioHubRow(id: "filters", title: String(localized: "Filtri za vse sezname"), symbol: "line.3.horizontal.decrease.circle", destination: .filters(nil))
    ]

    var body: some View {
        ReturningList(rowIDs: (personal + catalog + directories + filters).map(\.id)) { navigator in
            if let message = store.message {
                Section { Label(message, systemImage: "exclamationmark.triangle") }
            }
            if let station = recorder.station {
                Section("Snemanje") { StreamRecordingButton(track: station) }
            } else if let problem = recorder.problem {
                Section("Snemanje") { Label(problem, systemImage: "exclamationmark.triangle") }
            }
            Section("Osebno") { rows(personal, navigator) }
            Section("Imenik postaj") { rows(catalog, navigator) }
            Section("Prebrskaj") { rows(directories, navigator) }
            Section("Nastavitve") {
                rows(filters, navigator)
                Toggle("Samodejno povej novo skladbo", isOn: $announcesSongs)
            }
        } screen: { (destination: RadioDestination) in
            RadioDestinationView(destination: destination)
        }
        .navigationTitle("Radio")
        .onChange(of: announcesSongs) { saveAnnouncements() }
        .errorAlert($errorMessage)
        .task { await recorder.recoverDrafts(library: library) }
    }

    private func saveAnnouncements() {
        guard announcesSongs != store.library.announcesSongs else { return }
        do {
            try store.setAnnouncesSongs(announcesSongs)
        } catch {
            announcesSongs = store.library.announcesSongs
            errorMessage = error.localizedDescription
        }
    }

    private func rows(_ rows: [RadioHubRow], _ navigator: ListNavigator<RadioDestination>) -> some View {
        ForEach(rows) { row in
            OpenRow(title: row.title, symbol: row.symbol) {
                if case .filters = row.destination {
                    navigator.present(row.destination, from: row.id)
                } else {
                    navigator.open(row.destination, from: row.id)
                }
            }
            .accessibilityFocused(navigator.focus, equals: row.id)
        }
    }
}
