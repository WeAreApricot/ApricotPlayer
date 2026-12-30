import AppIntents

struct PlayLatestEpisodeIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Predvajaj najnovejšo epizodo"
    static let description: IntentDescription? = IntentDescription("Osveži izbrani podkast in predvaja najnovejšo epizodo.")

    @Parameter(title: "Podkast")
    var podcast: PodcastEntity

    static var parameterSummary: some ParameterSummary { Summary("Predvajaj najnovejšo epizodo podkasta \(\.$podcast)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let session = try IntentSession.require()
        let store = PodcastStore.shared
        await store.load()
        guard let id = store.feeds.first(where: { PodcastEntity.id(of: $0) == podcast.id })?.id else { throw PlaybackIntentError.missing }
        await refresh(id, in: store)
        guard let feed = store.feed(id) else { throw PlaybackIntentError.missing }
        let newest = PodcastFeed.newestFirst(feed.episodes).lazy.compactMap { feed.track(for: $0) }.first
        guard let newest else { throw PlaybackIntentError.nothingToPlay }
        try await session.play([newest])
        return .result()
    }

    /// A slow server must not delay listening. The refresh goes on and the newest known episode plays.
    @MainActor
    private func refresh(_ id: String, in store: PodcastStore) async {
        let refresh = Task { _ = await store.refresh([id]) }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await refresh.value }
            group.addTask { try? await Task.sleep(for: .seconds(6)) }
            await group.next()
            group.cancelAll()
        }
    }
}
