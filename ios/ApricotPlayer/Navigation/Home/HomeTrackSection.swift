import SwiftUI

/// A few recordings, which play at once, and the way to all of them.
struct HomeTrackSection: View {
    @Environment(Library.self) private var library
    let section: HomeSection
    let content: HomeContent
    let podcasts: PodcastStore
    let navigator: ListNavigator<HomeRoute>
    let focusChanged: (Bool) -> Void

    var body: some View {
        let tracks = content.rows[section] ?? []
        if !tracks.isEmpty {
            Section(String(localized: section.title)) {
                ForEach(tracks, id: \.id) { track in
                    let id = section.rowID(track)
                    TrackRow(track: track, voiceOverFocusChanged: focusChanged)
                        // Swipe buttons are VoiceOver actions as well.
                        .swipeActions(allowsFullSwipe: false) {
                            if podcasts.context(of: track) != nil {
                                Button("Podrobnosti epizode", systemImage: "info.circle") { navigator.open(.episode(track.id), from: id) }
                                    .tint(.blue)
                                if section == .new {
                                    Button("Označi kot poslušano", systemImage: "checkmark.circle") { markPlayed(track) }.tint(.green)
                                }
                            }
                        }
                        .accessibilityFocused(navigator.focus, equals: id)
                        .id(id)
                }
                if let whole = section.whole, content.showsWhole(section) {
                    OpenRow(title: String(localized: whole.title), symbol: whole.screen.symbol,
                            detail: String(localized: "Število: \(content.counts[section] ?? 0)")) {
                        navigator.open(.screen(whole.screen), from: section.wholeID)
                    }
                    .frame(minHeight: 44)
                    .accessibilityFocused(navigator.focus, equals: section.wholeID)
                    .id(section.wholeID)
                }
            }
        }
    }

    private func markPlayed(_ track: Track) {
        guard let context = podcasts.context(of: track) else { return }
        podcasts.setPlayed(true, episodeID: context.id, feedID: context.feedID, position: library.positions[track.id])
        PodcastSpeech.announce(String(localized: "Označeno kot poslušano"), short: String(localized: "Poslušano"))
    }
}
