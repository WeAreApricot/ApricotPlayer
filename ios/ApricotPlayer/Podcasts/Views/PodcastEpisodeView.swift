import SwiftUI

struct PodcastEpisodeView: View {
    @Environment(Library.self) private var library
    @Environment(\.locale) private var locale
    @Environment(Player.self) private var player
    @State private var opened = false
    var autoplay = true
    let context: PodcastEpisodeContext
    let store: PodcastStore

    var body: some View {
        let episode = current
        List {
            Section {
                VStack(alignment: .leading) {
                    Text(episode.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(context.feedTitle).foregroundStyle(.secondary)
                }
                if let track = context.track {
                    TrackRow(track: track, playbackButton: true)
                } else {
                    Label("Ta objava nima zvočnega posnetka.", systemImage: "speaker.slash")
                }
                if context.isSubscribed {
                    Button(episode.isPlayed ? "Označi kot neposlušano" : "Označi kot poslušano",
                           systemImage: episode.isPlayed ? "circle" : "checkmark.circle", action: togglePlayed)
                }
            }
            Section("Podatki") {
                if let date = episode.published {
                    LabeledContent("Objavljeno", value: PodcastText.date(date, locale: locale))
                }
                if let duration = episode.duration {
                    LabeledContent("Trajanje", value: PodcastText.duration(duration, locale: locale))
                }
                if context.isSubscribed {
                    LabeledContent("Stanje", value: episode.isPlayed ? String(localized: "Poslušano") : String(localized: "Neposlušano"))
                }
                if let page = episode.pageURL {
                    Link(destination: page) { Label("Odpri spletno stran epizode", systemImage: "safari") }
                    ShareLink("Deli epizodo", item: page)
                }
            }
            if let track = context.track { PodcastChaptersSection(episode: episode, track: track, store: store) }
            if !episode.summary.isEmpty {
                Section("Opis epizode") {
                    Text(PodcastHTML.linked(episode.summary)).textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Epizoda")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !opened else { return }
            opened = true
            if autoplay, let track = context.track { player.play(track) }
        }
        .task {
            store.clearNew(context.id)
            NoticeCenter.shared.markRead(episodeID: context.id)
        }
    }

    /// Stored state, or the preview when the podcast is not subscribed.
    private var current: PodcastEpisode {
        store.feed(context.feedID)?.episodes.first { $0.id == context.id } ?? context.episode
    }

    private func togglePlayed() {
        store.setPlayed(!current.isPlayed, episodeID: context.id, feedID: context.feedID, position: library.positions[context.id])
    }
}
