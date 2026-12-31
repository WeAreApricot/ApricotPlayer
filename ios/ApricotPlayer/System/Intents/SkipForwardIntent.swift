import AppIntents

struct SkipForwardIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Preskoči naprej"
    static let description: IntentDescription? = IntentDescription("Preskoči naprej za izbrani čas ali za čas iz nastavitev.")

    @Parameter(title: "Sekunde", description: "Brez vrednosti velja skok iz nastavitev.")
    var seconds: Int?

    static var parameterSummary: some ParameterSummary { Summary("Preskoči naprej za \(\.$seconds) s") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let player = try IntentSession.require().player
        guard player.canSeek else { throw PlaybackIntentError.cannotSkip }
        player.seek(to: player.elapsed + Double((seconds ?? player.preferences.skipForward).magnitude))
        return .result()
    }
}
