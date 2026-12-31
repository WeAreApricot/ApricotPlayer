import AppIntents

struct OpenSectionIntent: AppIntent {
    static let title: LocalizedStringResource = "Odpri razdelek"
    static let description: IntentDescription? = IntentDescription("Odpre izbrani razdelek ApricotPlayerja.")
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Razdelek")
    var section: AppSection

    static var parameterSummary: some ParameterSummary { Summary("Odpri \(\.$section)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        try IntentSession.require().requestedSection = section
        return .result()
    }
}
