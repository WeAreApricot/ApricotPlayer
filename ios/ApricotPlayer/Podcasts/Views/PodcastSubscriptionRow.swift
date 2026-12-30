import SwiftUI

/// Removal and refresh are swipe actions, which VoiceOver exposes itself; the rest are named actions.
struct PodcastSubscriptionRow: View {
    let feed: PodcastFeed
    let store: PodcastStore
    let open: () -> Void
    let edit: () -> Void
    let remove: () -> Void

    var body: some View {
        PodcastFeedRow(feed: feed, isRefreshing: store.refreshing.contains(feed.id), open: open)
            .swipeActions(allowsFullSwipe: false) {
                removeButton
                refreshButton.tint(.blue)
            }
            .contextMenu {
                refreshButton
                otherButtons
                ShareLink("Deli podkast", item: feed.siteURL ?? feed.url)
                removeButton
            }
            .accessibilityActions { otherButtons }
    }

    // The same commands appear in the swipe, context menu and VoiceOver presentations.
    private var removeButton: some View {
        Button("Prenehaj spremljati", systemImage: "trash", role: .destructive, action: remove)
    }

    private var refreshButton: some View {
        Button("Osveži", systemImage: "arrow.clockwise", action: refresh)
    }

    @ViewBuilder private var otherButtons: some View {
        if feed.unplayedCount > 0 {
            Button("Označi vse kot poslušano", systemImage: "checkmark.circle", action: markAllPlayed)
        }
        Button("Uredi naročnino", systemImage: "slider.horizontal.3", action: edit)
    }

    private func refresh() {
        Task {
            let summary = await store.refresh([feed.id])
            PodcastSpeech.announce(summary.message)
        }
    }

    private func markAllPlayed() {
        store.setAllPlayed(true, feedID: feed.id)
        PodcastSpeech.announce(String(localized: "Vse epizode so označene kot poslušane"))
    }
}
