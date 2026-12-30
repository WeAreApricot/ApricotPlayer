import AppIntents

struct PlayPlaylistIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Predvajaj seznam"
    static let description: IntentDescription? = IntentDescription("Predvaja izbrani seznam predvajanja od začetka.")

    @Parameter(title: "Seznam")
    var playlist: PlaylistEntity

    static var parameterSummary: some ParameterSummary { Summary("Predvajaj seznam \(\.$playlist)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let session = try IntentSession.require()
        guard let list = session.library.playlists.first(where: { $0.id == playlist.id }) else { throw PlaybackIntentError.missing }
        try await session.play(list.tracks)
        return .result()
    }
}
