import SwiftUI

struct GlobalSearch: View {
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    private let podcasts = PodcastStore.shared
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    Section("Išči po viru") {
                        NavigationLink("Podkasti") { PodcastsView() }
                        NavigationLink("Radio") { RadioView() }
                        NavigationLink("AudioVault") { AudioVaultView() }
                    }
                } else {
                    let feeds = podcasts.feeds.filter {
                        $0.title.localizedStandardContains(query) || $0.author.localizedStandardContains(query)
                    }
                    if !feeds.isEmpty {
                        Section("Naročnine") {
                            ForEach(feeds) { feed in
                                NavigationLink(feed.title) { PodcastFeedView(feedID: feed.id, store: podcasts) }
                            }
                        }
                    }
                    let lists = library.playlists.filter { $0.name.localizedStandardContains(query) }
                    if !lists.isEmpty {
                        Section("Seznami predvajanja") {
                            ForEach(lists) { list in
                                NavigationLink(list.name) { PlaylistView(playlist: list) }
                            }
                        }
                    }
                    let marks = library.bookmarks.filter { $0.name.localizedStandardContains(query) || $0.track.matches(query) }
                    if !marks.isEmpty {
                        Section("Zaznamki") {
                            ForEach(marks) { mark in
                                Button {
                                    player.play(mark.track, at: mark.seconds)
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(mark.name)
                                        if mark.name != mark.track.title { Text(mark.track.title).font(.subheadline) }
                                        Text(PlaybackTime.clock(mark.seconds))
                                            .accessibilityLabel(PlaybackTime.spoken(mark.seconds))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    Section("Posnetki in epizode") {
                        let found = matches
                        if found.isEmpty { Text("Ni zadetkov med posnetki.").foregroundStyle(.secondary) }
                        ForEach(Array(found.enumerated()), id: \.element.id) { index, track in
                            TrackRow(track: track, context: found, index: index)
                        }
                    }
                    Section {
                        NavigationLink("Išči po uvoženih prepisih") {
                            TranscriptSearchView(query: query, tracks: { transcriptSources })
                        }
                    }
                    Section("Na spletu") {
                        NavigationLink("Poišči med podkasti") { PodcastSearchView(query: query) }
                        NavigationLink("Poišči med radijskimi postajami") { RadioView(query: query) }
                        Link(destination: URL(string: "https://soundcloud.com/search")!.appending(queryItems: [URLQueryItem(name: "q", value: query)])) {
                            Label("Odpri iskanje na SoundCloudu", systemImage: "arrow.up.right.square")
                        }
                    }
                }
            }
            .navigationTitle("Iskanje")
            .task { await podcasts.load() }
            .searchable(text: $query, prompt: "Naslov, avtor, zaznamek ali prepis")
        }
    }

    private var transcriptSources: [Track] {
        library.allTracks + downloads.items + podcasts.feeds.flatMap { feed in
            feed.episodes.compactMap { feed.track(for: $0) }
        }
    }

    private var matches: [Track] {
        var seen = Set<String>()
        var results = (library.allTracks + downloads.items).filter { $0.matches(query) && seen.insert($0.id).inserted }
        for feed in podcasts.feeds {
            for episode in feed.episodes where episode.title.localizedStandardContains(query) {
                if let track = feed.track(for: episode), seen.insert(track.id).inserted { results.append(track) }
            }
        }
        return results
    }
}
