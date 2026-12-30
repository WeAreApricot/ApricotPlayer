import Foundation

/// The registration of this app with Google. It comes from the build setting
/// APRICOT_GOOGLE_IOS_CLIENT_ID. Without it the app syncs through a folder only.
struct DriveConfiguration: Sendable, Equatable {
    static let current = DriveConfiguration(
        clientID: Bundle.main.object(forInfoDictionaryKey: "APRICOT_GOOGLE_IOS_CLIENT_ID") as? String
    )
    private static let suffix = ".apps.googleusercontent.com"

    let clientID: String
    /// Google's scheme for iOS clients, the client ID backwards. The system's
    /// sign-in sheet catches it, so it needs no entry in Info.plist.
    let scheme: String

    var redirect: String { "\(scheme):/oauth2redirect" }

    init?(clientID: String?) {
        guard let clientID = clientID?.trimmingCharacters(in: .whitespaces), clientID.hasSuffix(Self.suffix),
              clientID.count > Self.suffix.count else { return nil }
        self.clientID = clientID
        scheme = "com.googleusercontent.apps.\(clientID.dropLast(Self.suffix.count))"
    }
}
