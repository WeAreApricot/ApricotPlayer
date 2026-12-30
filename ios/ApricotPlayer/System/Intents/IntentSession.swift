import Foundation

/// The session for intents that exist only in the app.
@MainActor
enum IntentSession {
    static func require() throws -> AppSession {
        guard let session = AppSession.current else { throw PlaybackIntentError.unavailable }
        return session
    }
}
