import CryptoKit
import Foundation

/// One sign-in with PKCE, as in rust/crates/apricot-sync/src/oauth.rs. An iOS
/// client has no secret, and the answer comes back through the app's scheme.
struct GoogleAuthorization: Sendable {
    /// The app's private data and the backups it made. Nothing else in Drive.
    static let scopes = [
        "https://www.googleapis.com/auth/drive.appdata", "https://www.googleapis.com/auth/drive.file",
    ]

    let configuration: DriveConfiguration
    let state = Self.random(32)
    let verifier = Self.random(48)

    var url: URL? {
        var parts = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")
        let challenge = Self.encode(Data(SHA256.hash(data: Data(verifier.utf8))))
        parts?.queryItems = [
            ("client_id", configuration.clientID), ("response_type", "code"),
            ("scope", Self.scopes.joined(separator: " ")), ("state", state),
            ("redirect_uri", configuration.redirect), ("code_challenge_method", "S256"),
            ("code_challenge", challenge), ("access_type", "offline"), ("prompt", "consent"),
        ].map { URLQueryItem(name: $0, value: $1) }
        return parts?.url
    }

    /// Accepts only an answer to this very request.
    func code(from callback: URL) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func values(_ name: String) -> [String] { items.filter { $0.name == name }.compactMap(\.value) }
        guard callback.scheme?.lowercased() == configuration.scheme.lowercased(), values("state") == [state],
              values("error").isEmpty, values("code").count == 1, let code = values("code").first, !code.isEmpty
        else { throw DriveError.denied }
        return code
    }

    private static func random(_ count: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        return encode(Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }))
    }

    private static func encode(_ data: Data) -> String {
        data.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }
}
