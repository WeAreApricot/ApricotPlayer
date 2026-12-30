import Foundation

/// Recognizes addresses that hold a login or a personal key.
/// An ordinary query, such as the one of a podcast statistics service, is not a login.
enum AddressPrivacy {
    private static let mediaFolders: Set<String> = ["live", "movie", "series", "timeshift"]
    private static let accountPages: Set<String> = ["get.php", "player_api.php", "xmltv.php"]
    private static let secretNames: Set<String> = [
        "accesskey", "accesstoken", "apikey", "auth", "authkey", "authorization", "authtoken", "credential", "credentials",
        "hdnea", "hdnts", "jwt", "key", "login", "pass", "passwd", "password", "privatekey", "pwd", "secret", "session",
        "sessionid", "sid", "sig", "sign", "signature", "token", "user", "userid", "username", "usertoken",
        "xamzcredential", "xamzsecuritytoken", "xamzsignature", "xgoogcredential", "xgoogsignature",
    ]

    static func carriesLogin(_ url: URL) -> Bool {
        if url.user() != nil || url.password() != nil { return true }
        let segments = url.path().split(separator: "/").map { $0.lowercased() }
        if segments.contains(where: accountPages.contains) { return true }
        // The Xtream form /live/USER/PASSWORD/123.ts.
        for (index, segment) in segments.enumerated() where mediaFolders.contains(segment) && segments.count >= index + 4 { return true }
        // The short Xtream form /USER/PASSWORD/123.ts. A numbered recording such as 12.mp3 is not one.
        if segments.count == 3 {
            let stream = segments[2].split(separator: ".")
            if let number = stream.first, number.allSatisfy(\.isNumber), stream.count == 1 || ["ts", "m3u8"].contains(stream[1]) { return true }
        }
        // Some services put the key behind the # sign.
        let queries = [url.query(), url.fragment()].compactMap(\.self)
        return queries.contains { query in
            query.split(whereSeparator: { "&;?".contains($0) }).contains { pair in
                let parts = pair.split(separator: "=", maxSplits: 1)
                guard parts.count == 2 else { return false }
                let name = parts[0].lowercased().filter { $0.isLetter || $0.isNumber }
                // Shoutcast numbers its public streams this way: ?sid=1.
                if name == "sid", parts[1].count < 4, parts[1].allSatisfy(\.isNumber) { return false }
                return secretNames.contains(name)
            }
        }
    }

    /// A server at home, which means nothing elsewhere and tells something about the listener.
    static func isAtHome(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased(), !host.isEmpty else { return false }
        if host.contains(":") { return host == "::1" || ["fe8", "fe9", "fea", "feb", "fc", "fd"].contains(where: host.hasPrefix) }
        let labels = host.split(separator: ".")
        let numbers = labels.compactMap { Int($0) }
        if numbers.count == 4, labels.count == 4 {
            switch (numbers[0], numbers[1]) {
            case (10, _), (127, _), (192, 168), (169, 254), (172, 16...31), (100, 64...127): return true
            default: return false
            }
        }
        return labels.count < 2 || ["local", "lan", "home", "internal"].contains(String(labels[labels.count - 1])) || host.hasSuffix(".home.arpa")
    }

    /// Whether the address may not leave the phone.
    static func isPrivate(_ url: URL) -> Bool { carriesLogin(url) || isAtHome(url) }

    /// Titles and notes can hold an address too.
    static func isPrivate(text: String) -> Bool {
        guard text.contains("://") else { return false }
        return text.split { $0.isWhitespace || "\"'<>()[]".contains($0) }.contains { word in
            guard let separator = word.firstRange(of: "://")?.lowerBound else { return false }
            let scheme = word[..<separator].reversed().prefix { $0.isLetter || $0.isNumber }.count
            let address = String(word[word.index(separator, offsetBy: -scheme)...]).replacing("&amp;", with: "&")
            // An address that cannot be read is treated as private.
            return URL(string: address).map(isPrivate) ?? true
        }
    }
}
