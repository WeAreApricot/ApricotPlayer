import Foundation

/// Why an IPTV source could not be used. No case carries an address.
enum IPTVError: LocalizedError, Equatable {
    case incomplete, needsWebAddress, invalidMAC
    case cannotSave, credentialsLocked, sourceGone, channelGone
    case playlistUnreadable, playlistTooLarge, hlsStream, noChannels
    case guideUnreadable, guideTooLarge, guideInvalid
    case connection, responseTooLarge, invalidData
    case http(Int)
    case loginRefused, portalRefused, noPlaybackLink, noEpisodes, unsupportedStream

    var errorDescription: String? {
        switch self {
        case .incomplete: String(localized: "Vpiši ime vira in naslov seznama ali strežnika.")
        case .needsWebAddress: String(localized: "Vpiši naslov, ki se začne s http:// ali https://.")
        case .invalidMAC: String(localized: "Vpiši naslov MAC portala kot šest parov, ločenih z dvopičji, na primer 00:1A:79:00:00:00.")
        case .cannotSave: String(localized: "Podatkov IPTV ni bilo mogoče varno shraniti na tem iPhonu.")
        case .credentialsLocked: String(localized: "Shranjene prijave na tem iPhonu ni mogoče odkleniti. Uredi vir in jo vpiši znova.")
        case .sourceGone: String(localized: "Vira tega kanala ni več v IPTV. Dodaj ga znova, da predvajaš kanal.")
        case .channelGone: String(localized: "Vir IPTV tega kanala ne ponuja več.")
        case .playlistUnreadable: String(localized: "Datoteke seznama ni bilo mogoče prebrati. Uredi vir in jo izberi znova.")
        case .playlistTooLarge: String(localized: "Seznam je prevelik.")
        case .hlsStream: String(localized: "Ta naslov je en tok HLS, ne seznam kanalov. Odpri ga kot povezavo.")
        case .noChannels: String(localized: "Seznam nima kanalov, ki bi jih bilo mogoče predvajati.")
        case .guideUnreadable: String(localized: "Programskega vodnika ni bilo mogoče prebrati.")
        case .guideTooLarge: String(localized: "Programski vodnik je prevelik.")
        case .guideInvalid: String(localized: "Programski vodnik ni veljaven vodnik XMLTV.")
        case .connection: String(localized: "Povezava s ponudnikom IPTV ni uspela. Preveri naslov in internetno povezavo.")
        case .responseTooLarge: String(localized: "Ponudnik IPTV je poslal preveč podatkov.")
        case .invalidData: String(localized: "Ponudnik IPTV je poslal podatke, ki jih ni bilo mogoče prebrati.")
        case .http(let code): String(localized: "Ponudnik IPTV je vrnil napako (HTTP \(String(code))).")
        case .loginRefused: String(localized: "Ponudnik IPTV prijave ni sprejel. Preveri uporabniško ime in geslo.")
        case .portalRefused: String(localized: "Portal IPTV povezave ni sprejel. Preveri naslov MAC.")
        case .noPlaybackLink: String(localized: "Portal IPTV za ta kanal ni dal povezave za predvajanje.")
        case .noEpisodes: String(localized: "Ponudnik za to serijo nima epizod.")
        case .unsupportedStream: String(localized: "iOS ne podpira vrste toka, ki jo uporablja ta kanal.")
        }
    }

    init(_ failure: HTTPFailure) {
        self = switch failure {
        case .connection: .connection
        case .status(let code): .http(code)
        case .tooLarge: .responseTooLarge
        case .insecure, .insecureRedirect: .connection
        }
    }

    /// The reason to throw for a failed request: the rules about HTTP have their own.
    static func reason(_ failure: HTTPFailure) -> any Error {
        switch failure {
        case .insecure: StreamError.insecure
        case .insecureRedirect: StreamError.insecureRedirect
        default: IPTVError(failure)
        }
    }

    /// The explanation of any error of a source, never with an address.
    static func text(_ error: any Error) -> String {
        if let error = error as? StreamError { return error.localizedDescription }
        return (error as? IPTVError ?? .connection).localizedDescription
    }
}
