import Foundation

/// The commands the widgets share with the app.
@MainActor
protocol PlaybackControlling: AnyObject {
    var isPlaying: Bool { get }
    /// Returns once sound plays, or throws the reason why it does not.
    func startListening() async throws
    func pauseListening()
    /// Returns the bookmarked position.
    func bookmarkPosition() throws -> Double
}

/// The widget extension compiles these intents too, but iOS runs them in the app. Only the app sets `playback`.
@MainActor
enum PlaybackBridge {
    static var playback: (any PlaybackControlling)?

    static func require() throws -> any PlaybackControlling {
        guard let playback else { throw PlaybackIntentError.unavailable }
        return playback
    }
}
