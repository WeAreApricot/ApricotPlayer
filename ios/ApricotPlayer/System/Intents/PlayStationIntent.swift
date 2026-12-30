import AppIntents

struct PlayStationIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Predvajaj radijsko postajo"
    static let description: IntentDescription? = IntentDescription("Predvaja lastno, priljubljeno ali nedavno postajo.")

    @Parameter(title: "Postaja")
    var station: StationEntity

    static var parameterSummary: some ParameterSummary { Summary("Predvajaj postajo \(\.$station)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        let session = try IntentSession.require()
        guard let station = StationQuery.stations().first(where: { $0.id == station.id }), let track = station.track() else {
            throw PlaybackIntentError.missing
        }
        try await session.play([track])
        RadioStore.shared.played(station)
        return .result()
    }
}
