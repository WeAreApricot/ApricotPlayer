import SwiftUI

/// Opens the details. Swipe buttons are VoiceOver actions too, so only the remaining
/// commands are declared as accessibility actions; nothing appears twice.
struct PodcastEpisodeRow: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Downloads.self) private var downloads
    @Environment(\.locale) private var locale
    let context: PodcastEpisodeContext
    var showsFeed = false
    let isDownloaded: Bool
    let store: PodcastStore
    let open: () -> Void
    @State private var isConfirmingOlder = false

    var body: some View {
        Button(action: open) {
            HStack {
                VStack(alignment: .leading) {
                    Text(context.episode.title)
                        .font(.headline)
                        .foregroundStyle(context.episode.isPlayed ? .secondary : .primary)
                    if showsFeed { Text(context.feedTitle).font(.subheadline).foregroundStyle(.primary) }
                    Text(facts).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                PodcastDisclosure()
            }
        }
        .tint(.primary)
        .swipeActions(edge: .leading) {
            if context.track != nil {
                playButton.tint(.green)
            }
        }
        .swipeActions(edge: .trailing) {
            if context.isSubscribed { playedButton.tint(.blue) }
            if canDownload {
                Button("Prenesi", systemImage: "arrow.down.circle", action: download).tint(.indigo)
            }
        }
        .contextMenu {
            if context.track != nil {
                playButton
                listeningButtons
            }
            if canDownload { Button("Prenesi", systemImage: "arrow.down.circle", action: download) }
            if context.isSubscribed {
                playedButton
                olderButton
            }
        }
        .accessibilityActions {
            if context.track != nil { listeningButtons }
            if context.isSubscribed { olderButton }
        }
        .alert("Označim starejše epizode kot poslušane?", isPresented: $isConfirmingOlder) {
            Button("Označi", action: markOlderPlayed)
            Button("Prekliči", role: .cancel) { }
        } message: {
            Text("Velja za vse epizode, objavljene pred epizodo \(context.episode.title).")
        }
    }

    // Shared by the swipe, context menu and VoiceOver presentations of the same command.
    private var playedButton: some View {
        Button(context.episode.isPlayed ? "Označi kot neposlušano" : "Označi kot poslušano",
               systemImage: context.episode.isPlayed ? "circle" : "checkmark.circle", action: togglePlayed)
    }

    private var playButton: some View {
        Button(position == nil ? "Predvajaj" : "Nadaljuj", systemImage: "play", action: play)
    }

    private var olderButton: some View {
        Button("Označi starejše kot poslušano", systemImage: "checkmark.circle.badge.questionmark") { isConfirmingOlder = true }
    }

    @ViewBuilder private var listeningButtons: some View {
        Button("Predvajaj naslednje", systemImage: "text.insert", action: playNext)
        Button(isLater ? "Odstrani s seznama za pozneje" : "Poslušaj pozneje", systemImage: "clock", action: toggleLater)
        Button(isFavorite ? "Odstrani iz priljubljenih" : "Dodaj med priljubljene",
               systemImage: isFavorite ? "heart.slash" : "heart", action: toggleFavorite)
    }

    /// Where an unfinished episode continues.
    private var position: Double? {
        guard !context.episode.isPlayed, let position = library.positions[context.id], position > 0 else { return nil }
        return position
    }

    private var isLater: Bool { library.later.contains { $0.id == context.id } }
    private var isFavorite: Bool { library.favorites.contains { $0.id == context.id } }
    private var canDownload: Bool { context.track != nil && !isDownloaded }

    private var facts: String {
        let episode = context.episode
        var parts: [String] = []
        if episode.isNew { parts.append(String(localized: "Novo")) }
        if context.isSubscribed, episode.isPlayed { parts.append(String(localized: "Poslušano")) }
        if isDownloaded { parts.append(String(localized: "Preneseno")) }
        if episode.mediaURL == nil { parts.append(String(localized: "Brez zvoka")) }
        if let date = episode.published { parts.append(PodcastText.date(date, locale: locale)) }
        if let position {
            let left = episode.duration.map { $0 - position }
            if let left, left > 0 {
                parts.append(String(localized: "Še \(PodcastText.duration(left, locale: locale))"))
            } else {
                parts.append(String(localized: "Začeto, \(PlaybackTime.clock(position))"))
            }
        } else if let duration = episode.duration { parts.append(PodcastText.duration(duration, locale: locale)) }
        return parts.joined(separator: ", ")
    }

    private func play() {
        guard let track = context.track else { return }
        store.clearNew(context.id)
        player.play(track)
    }

    private func download() {
        guard let track = context.track else { return }
        downloads.start(track)
    }

    // The shared library, queue and downloads announce their own results.
    private func playNext() {
        guard let track = context.track else { return }
        player.enqueue(track, next: true)
    }

    private func toggleLater() {
        guard let track = context.track else { return }
        library.toggleLater(track)
    }

    private func toggleFavorite() {
        guard let track = context.track else { return }
        library.toggleFavorite(track)
    }

    private func markOlderPlayed() {
        let count = store.markOlderPlayed(than: context.id, feedID: context.feedID)
        PodcastSpeech.announce(String(localized: "Označeno kot poslušano: \(PodcastText.episodes(count))"), short: PodcastText.episodes(count))
    }

    private func togglePlayed() {
        let played = !context.episode.isPlayed
        store.setPlayed(played, episodeID: context.id, feedID: context.feedID, position: library.positions[context.id])
        PodcastSpeech.announce(played ? String(localized: "Označeno kot poslušano") : String(localized: "Označeno kot neposlušano"),
                               short: played ? String(localized: "Poslušano") : String(localized: "Neposlušano"))
    }
}
