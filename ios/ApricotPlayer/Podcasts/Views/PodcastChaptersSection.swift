import SwiftUI

/// Chapters that the feed names. Choosing one starts the episode there.
struct PodcastChaptersSection: View {
    @Environment(Player.self) private var player
    let episode: PodcastEpisode
    let track: Track
    let store: PodcastStore
    @State private var loaded: [Chapter]?
    @State private var errorMessage: String?
    @State private var attempt = 0

    var body: some View {
        let inline = PodcastChapters.inline(episode)
        let chapters = inline.isEmpty ? loaded ?? [] : inline
        let address = inline.isEmpty ? PodcastChapters.address(episode) : nil
        if !chapters.isEmpty || (address != nil && loaded == nil) {
            Section("Poglavja") {
                ForEach(chapters) { chapter in
                    Button { player.play(track, at: chapter.start) } label: {
                        HStack {
                            Text(chapter.title).foregroundStyle(.primary)
                            Spacer()
                            Text(PlaybackTime.clock(chapter.start)).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44)
                    }
                    .tint(.primary)
                    .accessibilityLabel(chapter.title)
                    .accessibilityValue(PlaybackTime.spoken(chapter.start))
                    .accessibilityHint("Predvaja od tega poglavja")
                }
                if let errorMessage {
                    Text(errorMessage)
                    Button("Poskusi znova", systemImage: "arrow.clockwise") { attempt += 1 }
                } else if chapters.isEmpty {
                    ProgressView("Nalaganje poglavij")
                }
            }
            .task(id: attempt) { await load(address) }
        }
    }

    private func load(_ address: URL?) async {
        guard let address, loaded == nil else { return }
        do {
            let chapters = try await store.service.chapters(address, duration: episode.duration)
            loaded = chapters
            errorMessage = nil
        } catch {
            if !Task.isCancelled { errorMessage = PodcastError(error).localizedDescription }
        }
    }
}
