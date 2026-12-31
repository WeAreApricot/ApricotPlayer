import Foundation

extension URL {
    var isWebAddress: Bool {
        guard let scheme = scheme?.lowercased(), let host = host(), !host.isEmpty else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// An address that may hold a login or a token: a user name, any query, or
    /// the Xtream form of the path. Wider than `holdsCredentials`, because it
    /// decides what stays out of history and files.
    var carriesLogin: Bool {
        if let query = query(), !query.isEmpty { return true }
        return holdsCredentials
    }

    /// Only where the address goes, for showing.
    var maskedAddress: String {
        "\(scheme ?? "https")://\(host() ?? "")/…"
    }

    func hasSameOrigin(as other: URL?) -> Bool {
        scheme?.lowercased() == other?.scheme?.lowercased() && host()?.lowercased() == other?.host()?.lowercased() && port == other?.port
    }

    static func web(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), url.isWebAddress else { return nil }
        return url
    }

    /// The folder of Radio and IPTV data.
    static var broadcastDirectory: URL {
        applicationSupportDirectory.appending(path: "Broadcast", directoryHint: .isDirectory)
    }
}
