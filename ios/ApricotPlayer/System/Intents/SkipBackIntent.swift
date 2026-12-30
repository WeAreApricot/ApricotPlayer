import AppIntents

struct SkipBackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Preskoči nazaj"
    static let description: IntentDescription? = IntentDescription("Preskoči nazaj za izbrani čas ali za čas iz nastavitev.")

    @Parameter(title: "Sekunde", description: "Brez vrednosti velja skok iz nastavitev.")
    var seconds: Int?

    static var parameterSummary: some ParameterSummary { Summary("Preskoči nazaj za \(\.$seconds) s") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let player = try IntentSession.require().player
        guard player.canSeek else { throw PlaybackIntentError.cannotSkip }
        player.seek(to: player.elapsed - Double((seconds ?? player.preferences.skipBack).magnitude))
        return .result()
    }
}
