import AppIntents

struct SleepTimerIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Nastavi časovnik spanja"
    static let description: IntentDescription? = IntentDescription("Ustavi predvajanje po izbranem času. Vrednost 0 časovnik izklopi.")

    @Parameter(title: "Minute", default: 30, inclusiveRange: (0, 240))
    var minutes: Int

    static var parameterSummary: some ParameterSummary { Summary("Ustavi predvajanje čez \(\.$minutes) min") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let player = try IntentSession.require().player
        guard minutes > 0 else {
            player.setSleepTimer(.off)
            return .result(dialog: "Časovnik spanja je izklopljen.")
        }
        guard player.current != nil else { throw PlaybackIntentError.nothingToPlay }
        player.setSleepTimer(.until(.now.addingTimeInterval(Double(minutes) * 60)))
        let length = Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
        return .result(dialog: "Časovnik spanja je nastavljen, \(length).")
    }
}
