import Foundation

/// One sign-in with PKCE. The answer comes back through the app's scheme.
struct ServiceAuthorization: Sendable {
    let provider: ServiceProvider
    let state = PKCE.random(32)
    let verifier = PKCE.random(48)

    var url: URL {
        let values = [
            "client_id": provider.clientID, "response_type": "code", "scope": provider.scopes.joined(separator: " "),
            "state": state, "redirect_uri": provider.redirect, "code_challenge_method": "S256",
            "code_challenge": PKCE.challenge(of: verifier),
        ].merging(provider.extras) { value, _ in value }
        return provider.authorize.appending(queryItems: values.map { URLQueryItem(name: $0, value: $1) })
    }

    /// Accepts only an answer to this very request.
    func code(from callback: URL) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func values(_ name: String) -> [String] { items.filter { $0.name == name }.compactMap(\.value) }
        guard callback.scheme?.lowercased() == provider.scheme.lowercased(), values("state") == [state],
              values("error").isEmpty, values("code").count == 1, let code = values("code").first, !code.isEmpty
        else { throw ServiceError.denied }
        return code
    }
}
