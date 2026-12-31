import SwiftUI

/// Rows shared by the feed, preview and new-episode screens.
struct PodcastEpisodeList: View {
    @Environment(Downloads.self) private var downloads
    let contexts: [PodcastEpisodeContext]
    var showsFeed = false
    let store: PodcastStore
    let focus: AccessibilityFocusState<String?>.Binding
    let open: (PodcastEpisodeContext) -> Void

    var body: some View {
        let downloaded = Set(downloads.items.map(\.id))
        ForEach(contexts) { context in
            PodcastEpisodeRow(context: context, showsFeed: showsFeed, isDownloaded: downloaded.contains(context.id),
                              store: store) { open(context) }
                .accessibilityFocused(focus, equals: context.id)
        }
    }
}
