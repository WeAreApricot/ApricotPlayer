import Foundation

/// The registration of this app with an online service.
struct ServiceProvider: Sendable {
    let service: OnlineService
    let clientID: String
    /// The system's sign-in sheet catches it, so it needs no entry in Info.plist.
    let scheme: String
    let redirect: String
    let authorize: URL
    let token: URL
    let revoke: URL?
    let scopes: [String]
    var extras: [String: String] = [:]

    /// Where the refresh token is kept in the Keychain.
    var secret: String { "\(service.rawValue).refresh" }
}

extension ServiceProvider {
    /// Signs in with the same Google client as the sync, but asks only for YouTube.
    static let youtube = DriveConfiguration.current.map {
        ServiceProvider(
            service: .youtube, clientID: $0.clientID, scheme: $0.scheme, redirect: $0.redirect,
            authorize: URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!,
            token: URL(string: "https://oauth2.googleapis.com/token")!,
            revoke: URL(string: "https://oauth2.googleapis.com/revoke")!,
            scopes: ["https://www.googleapis.com/auth/youtube"],
            extras: ["access_type": "offline", "prompt": "consent"]
        )
    }

    static let spotify = spotify(clientID: Bundle.main.object(forInfoDictionaryKey: "APRICOT_SPOTIFY_CLIENT_ID") as? String)

    static func spotify(clientID: String?) -> ServiceProvider? {
        guard let clientID = clientID?.trimmed, clientID.wholeMatch(of: /[0-9a-f]{32}/) != nil else { return nil }
        return ServiceProvider(
            service: .spotify, clientID: clientID, scheme: "apricotplayer-spotify",
            redirect: "apricotplayer-spotify://callback",
            authorize: URL(string: "https://accounts.spotify.com/authorize")!,
            token: URL(string: "https://accounts.spotify.com/api/token")!,
            revoke: nil,
            scopes: [
                "user-library-read", "user-library-modify", "playlist-read-private", "playlist-read-collaborative",
                "playlist-modify-public", "playlist-modify-private", "user-follow-read", "user-read-playback-state",
                "user-modify-playback-state", "user-read-currently-playing", "user-read-recently-played", "user-top-read",
            ]
        )
    }
}
