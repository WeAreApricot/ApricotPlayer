import AppIntents

/// Conforms to the playback intent because that makes iOS run it in the app, also from a widget.
struct AddBookmarkIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Dodaj zaznamek"
    static let description: IntentDescription? = IntentDescription("Shrani zaznamek na trenutnem mestu posnetka.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let seconds = try PlaybackBridge.require().bookmarkPosition()
        let position = Duration.seconds(Int(seconds)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
        return .result(dialog: "Zaznamek je dodan na času \(position).")
    }
}
