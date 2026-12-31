import Foundation

/// Why a stream cannot be opened. No case carries an address.
enum StreamError: LocalizedError, Equatable {
    case connection
    /// The source has a login and its HTTP connection is not confirmed.
    case insecure
    case insecureRedirect, needsPrivateSource
    case refused
    case status(Int)
    case emptyPlaylist, webPage
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .connection: String(localized: "Povezave z virom ni bilo mogoče vzpostaviti. Preveri omrežje in poskusi znova.")
        case .insecure: String(localized: "Ta vir s prijavo uporablja nezaščiteno povezavo HTTP. Dovoliš jo lahko pri urejanju vira.")
        case .insecureRedirect: String(localized: "Ponudnik je varno povezavo preusmeril na nezaščiteno, zato je ApricotPlayer ni odprl.")
        case .needsPrivateSource: String(localized: "Ta nezaščitena povezava HTTP vsebuje prijavo. Dodaj jo med Moje postaje ali v IPTV, kjer jo lahko dovoliš.")
        case .refused: String(localized: "Strežnik dostopa do tega vira ni dovolil. Preveri prijavo ali naročnino pri ponudniku.")
        case .status(let code): String(localized: "Strežnik tega vira je vrnil napako (HTTP \(String(code))).")
        case .emptyPlaylist: String(localized: "Seznam predvajanja na tem naslovu ne navaja nobenega toka.")
        case .webPage: String(localized: "Na tem naslovu je spletna stran, ne zvočni ali video tok.")
        case .unsupported(let format): String(localized: "iOS ne podpira oblike tega toka: \(format). Pri ponudniku poišči tok HLS, AAC ali MP3.")
        }
    }
}
