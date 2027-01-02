import Foundation

/// Decides which addresses from other apps ApricotPlayer accepts.
enum SharedLink {
    enum Refusal: Error, Equatable {
        case notWeb, insecure, login, streamingService

        var explanation: LocalizedStringResource {
            switch self {
            case .notWeb: "To ni spletna povezava. Deli povezavo, ki se začne s https."
            case .insecure: "Ta povezava ni zaščitena. ApricotPlayer sprejme samo naslove HTTPS."
            case .login: "Ta povezava vsebuje prijavo ali osebni ključ, zato je ApricotPlayer ne shrani. Deli javno povezavo."
            case .streamingService: "Povezavo do YouTuba prilepi v iskalno polje v razdelku YouTube. Povezavo do Spotifyja odpri v aplikaciji Spotify."
            }
        }
    }

    private static let streamingServices = [
        "youtube.com", "youtu.be", "youtube-nocookie.com", "googlevideo.com", "spotify.com", "spotify.link", "spoti.fi",
    ]

    static func check(_ url: URL) throws(Refusal) {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host()?.lowercased(), !host.isEmpty else { throw .notWeb }
        if streamingServices.contains(where: { host == $0 || host.hasSuffix("." + $0) }) { throw .streamingService }
        if AddressPrivacy.carriesLogin(url) { throw .login }
        if scheme != "https" { throw .insecure }
    }
}
