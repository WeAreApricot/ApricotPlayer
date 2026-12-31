import SwiftUI
import UIKit

struct StationDetailsView: View {
    let station: Station
    @Environment(Player.self) private var player
    @State private var store = RadioStore.shared
    @State private var song: String?
    @State private var isAsking = false
    @State private var errorMessage: String?

    private var track: Track? { station.track() }

    var body: some View {
        List {
            Section {
                if let track { TrackRow(track: track) }
                Button(
                    store.isFavorite(station) ? "Odstrani iz priljubljenih postaj" : "Dodaj med priljubljene postaje",
                    systemImage: store.isFavorite(station) ? "star.slash" : "star", action: toggleFavorite)
                Button(isAsking ? "Preverjanje skladbe …" : "Povej, kaj se predvaja", systemImage: "music.note", action: askForSong)
                if let song { LabeledContent("Trenutna skladba", value: song) }
                if let track { StreamRecordingButton(track: track) }
            }
            if !station.isCustom {
                Section("Podatki") {
                    detail("Država", station.country)
                    detail("Regija", station.state)
                    detail("Jezik", station.language)
                    detail("Oznake", station.tags.split(separator: ",").map { String($0).trimmed }.formatted(.list(type: .and, width: .narrow)))
                    detail("Kodek", station.codec)
                    if station.bitrate > 0 { detail("Bitna hitrost", "\(station.bitrate) kbps") }
                    LabeledContent("Glasovi", value: station.votes, format: .number)
                    LabeledContent("Poslušanja", value: station.clickcount, format: .number)
                    LabeledContent("Delovala ob zadnjem preverjanju") { Text(station.lastcheckok == 1 ? "Da" : "Ne") }
                }
            }
            Section("Dejanja") {
                Button("Kopiraj ime postaje", systemImage: "doc.on.doc", action: copyName)
                // An address with a login is not put on the clipboard.
                if let url = station.streamURL {
                    Button("Kopiraj naslov toka", systemImage: "link") { copy(url) }
                }
                if let page = URL.web(station.homepage) {
                    Link(destination: page) { Label("Odpri spletno stran postaje", systemImage: "safari") }
                }
                if !station.isCustom {
                    Button("Glasuj za to postajo", systemImage: "hand.thumbsup", action: vote)
                }
            }
        }
        .navigationTitle(station.name)
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($errorMessage)
        .recordsStations(Station.rows([station]))
    }

    @ViewBuilder
    private func detail(_ title: LocalizedStringKey, _ value: String) -> some View {
        if !value.isEmpty { LabeledContent(title, value: value) }
    }

    private func toggleFavorite() {
        do {
            // The button's new name is the confirmation.
            try store.toggleFavorite(station)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func askForSong() {
        guard !isAsking else { return }
        if player.current?.id == track?.id, let title = player.streamTitle {
            show(title)
            return
        }
        guard let track else { return }
        isAsking = true
        Task {
            defer { isAsking = false }
            do {
                show(try await SongReader().song(of: track))
            } catch is CancellationError {
            } catch {
                song = nil
                errorMessage = error.localizedDescription
            }
        }
    }

    private func show(_ title: String) {
        song = title
        BroadcastAnnouncement.post(title)
    }

    private func copyName() {
        UIPasteboard.general.string = station.name
        BroadcastAnnouncement.post(String(localized: "Ime postaje je kopirano."))
    }

    private func copy(_ url: URL) {
        UIPasteboard.general.string = url.absoluteString
        BroadcastAnnouncement.post(String(localized: "Naslov toka je kopiran."))
    }

    private func vote() {
        Task {
            do {
                try await store.client.vote(station.id)
                BroadcastAnnouncement.post(String(localized: "Glas je zabeležen."))
            } catch is CancellationError {
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
