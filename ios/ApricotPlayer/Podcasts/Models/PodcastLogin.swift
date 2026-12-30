import Foundation

/// The login of a private feed. It is kept only in the Keychain.
struct PodcastLogin: Codable, Equatable, Sendable {
    var user: String
    var password: String

    var authorization: String { "Basic " + Data("\(user):\(password)".utf8).base64EncodedString() }

    /// Takes a login out of a typed address, so the address itself can be saved and shown.
    static func split(_ input: String) -> (address: String, login: PodcastLogin?) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: text), let user = parts.user, !user.isEmpty else { return (text, nil) }
        let login = PodcastLogin(user: user, password: parts.password ?? "")
        parts.user = nil
        parts.password = nil
        return (parts.string ?? text, login)
    }

    static func secretKey(_ feedID: String) -> String { "podcast.\(feedID)" }
}
