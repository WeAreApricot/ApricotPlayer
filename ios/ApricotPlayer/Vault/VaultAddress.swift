import Foundation

enum VaultAddress {
    static let base = URL(string: "https://direct.audiovault.net")!
    static let home = base.appending(path: "/")
    static let login = base.appending(path: "login")
    static let register = base.appending(path: "register")
    static let help = base.appending(path: "faq")

    private static let trustedHosts: Set<String> = [
        "direct.audiovault.net", "www.audiovault.net", "audiovault.net"
    ]

    static func catalog(_ category: VaultCategory, query: String) -> URL {
        let page = base.appending(path: category.rawValue)
        return URL(string: "\(page.absoluteString)?\(form([("search", query)]))") ?? page
    }

    static func download(_ number: String) -> URL {
        base.appending(path: "download/\(number)")
    }

    static func isTrusted(_ url: URL) -> Bool {
        guard isSecure(url), let host = url.host()?.lowercased() else { return false }
        return trustedHosts.contains(host)
    }

    static func isSecure(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.user() == nil && url.password() == nil
    }

    static func isLogin(_ url: URL?) -> Bool {
        url?.pathComponents.last == "login"
    }

    /// `application/x-www-form-urlencoded` text. `URLComponents` would leave "+" as it is.
    static func form(_ fields: [(String, String)]) -> String {
        fields.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&")
    }

    private static func encode(_ text: String) -> String {
        let unreserved = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
        )
        return text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }
}
