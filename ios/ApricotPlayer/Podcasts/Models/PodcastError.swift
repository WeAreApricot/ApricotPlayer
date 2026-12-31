import Foundation

enum PodcastError: LocalizedError, Equatable {
    case invalidAddress, notAFeed, invalidXML, tooLarge, offline, insecure, timedOut, network
    case http(Int)
    case invalidResponse, noFeedForPodcast, alreadySubscribed(String)
    case unreadableFile, noFeedsInFile, notificationsDenied
    case loginRequired, loginNotSaved, invalidChapters

    var errorDescription: String? {
        switch self {
        case .invalidAddress: String(localized: "Naslov ni veljaven. Vnesi naslov vira RSS ali Atom, ki se začne s https:// ali http://.")
        case .notAFeed: String(localized: "Na tem naslovu ni vira RSS ali Atom.")
        case .invalidXML: String(localized: "Vira ni bilo mogoče prebrati, ker je njegova vsebina poškodovana.")
        case .tooLarge: String(localized: "Vir je prevelik za varno odpiranje.")
        case .offline: String(localized: "Ni internetne povezave. Shranjene epizode ostanejo na voljo.")
        case .insecure: String(localized: "Varne povezave s strežnikom ni bilo mogoče vzpostaviti.")
        case .timedOut: String(localized: "Strežnik ni odgovoril pravočasno. Poskusi znova.")
        case .network: String(localized: "Povezava ni uspela. Poskusi znova.")
        case .http(let code): String(localized: "Strežnik je vrnil napako \(code).")
        case .invalidResponse: String(localized: "Imenik podkastov je vrnil neveljaven odgovor.")
        case .noFeedForPodcast: String(localized: "Ta oddaja nima javnega vira, na katerega bi se lahko naročil z naslovom.")
        case .alreadySubscribed(let title): String(localized: "Podkast \(title) je že med naročninami.")
        case .unreadableFile: String(localized: "Datoteke ni bilo mogoče prebrati. Izberi OPML ali rss_feeds.json.")
        case .noFeedsInFile: String(localized: "V datoteki ni veljavnih naročnin.")
        case .loginRequired: String(localized: "Ta vir zahteva veljavno uporabniško ime in geslo.")
        case .loginNotSaved: String(localized: "Prijave ni bilo mogoče shraniti v Keychain. Prejšnje stanje je ostalo nespremenjeno.")
        case .invalidChapters: String(localized: "Poglavij te epizode ni bilo mogoče prebrati.")
        case .notificationsDenied: String(localized: "Obvestila so izklopljena. Omogoči jih v aplikaciji Nastavitve pri ApricotPlayerju.")
        }
    }

    init(_ error: any Error) {
        if let error = error as? PodcastError {
            self = error
            return
        }
        self = switch (error as? URLError)?.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: .offline
        case .timedOut: .timedOut
        case .appTransportSecurityRequiresSecureConnection, .secureConnectionFailed,
             .serverCertificateUntrusted, .serverCertificateHasBadDate: .insecure
        default: .network
        }
    }
}
