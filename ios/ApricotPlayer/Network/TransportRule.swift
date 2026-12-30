import Foundation

/// The one decision about plain HTTP. HTTPS is always allowed; iOS itself lets
/// HTTP through, so every request to a chosen server must pass this rule.
enum TransportRule: Equatable, Sendable {
    /// Services chosen by the app, such as Radio Browser: never HTTP.
    case fixed
    /// Public radio, podcasts and links, whose servers may offer nothing better.
    case open
    /// A source with a login: HTTP only after the listener confirmed it for this source.
    case login(allowsHTTP: Bool)

    func permits(_ url: URL) -> Bool {
        guard url.isWebAddress else { return false }
        if url.isSecure { return true }
        return switch self {
        case .fixed: false
        case .open: true
        case .login(let allowsHTTP): allowsHTTP
        }
    }

    /// A login that started over HTTPS never continues over HTTP, also when the
    /// source may use HTTP: the server must not decide that instead of the listener.
    func permitsRedirect(from hop: URL, to target: URL) -> Bool {
        guard permits(target) else { return false }
        if target.isSecure || !hop.isSecure { return true }
        return switch self {
        case .fixed, .login: false
        case .open: !hop.holdsCredentials
        }
    }
}
