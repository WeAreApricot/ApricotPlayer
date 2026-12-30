import AppIntents

struct TogglePlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Predvajaj ali ustavi"
    static let description: IntentDescription? = IntentDescription("Ustavi predvajanje ali ga nadaljuje na istem mestu.")

    @MainActor
    func perform() async throws -> some IntentResult {
        let playback = try PlaybackBridge.require()
        if playback.isPlaying { playback.pauseListening() } else { try await playback.startListening() }
        return .result()
    }
}
