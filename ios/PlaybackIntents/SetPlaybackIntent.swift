import AppIntents

/// The switch in Control Center. It carries the wanted state, so an old picture of the state never inverts it.
struct SetPlaybackIntent: SetValueIntent, AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Nastavi predvajanje"
    static let isDiscoverable = false

    @Parameter(title: "Predvajaj")
    var value: Bool

    @MainActor
    func perform() async throws -> some IntentResult {
        let playback = try PlaybackBridge.require()
        if value { try await playback.startListening() } else { playback.pauseListening() }
        return .result()
    }
}
