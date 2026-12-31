import AppIntents

struct ResumeListeningIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Nadaljuj poslušanje"
    static let description: IntentDescription? = IntentDescription("Nadaljuje zadnji posnetek na shranjenem mestu.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await IntentSession.require().startListening()
        return .result()
    }
}
