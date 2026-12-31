import Foundation

enum VaultError: LocalizedError, Equatable, Sendable {
    case untrustedAddress
    case loginPage
    case loginFailed
    case loginRequired
    case accessDenied
    case notFound
    case serverUnavailable
    case unexpectedStatus(Int)
    case offline
    case connection(String)
    case invalidPage
    case notAudio
    case tooLarge
    case notEnoughSpace
    case damagedPackage
    case unsafePackage
    case noEpisodes
    case unsupportedAudio
    case dailyLimit
    case cannotResume
    case cannotStream
    case severalRecordings
    case keychain

    var errorDescription: String? {
        switch self {
        case .untrustedAddress:
            String(localized: "AudioVault je vrnil naslov, ki mu ni mogoče zaupati.")
        case .loginPage:
            String(localized: "AudioVault ni vrnil veljavnega obrazca za prijavo. Poskusi pozneje.")
        case .loginFailed:
            String(localized: "E-poštni naslov ali geslo za AudioVault ni pravilno.")
        case .loginRequired:
            String(localized: "Za poslušanje in prenose se prijavi v svoj račun AudioVault.")
        case .accessDenied:
            String(localized: "AudioVault je zavrnil dostop. Račun je morda blokiran zaradi dnevne omejitve prenosov. Stanje preveri na strani AudioVault.")
        case .notFound:
            String(localized: "Tega naslova ni več v AudioVaultu.")
        case .serverUnavailable:
            String(localized: "AudioVault trenutno ni na voljo. Poskusi pozneje.")
        case .unexpectedStatus(let code):
            String(localized: "AudioVault je vrnil nepričakovan odgovor \(code).")
        case .offline:
            String(localized: "Ni internetne povezave. Že preneseni posnetki so na voljo v razdelku Na napravi.")
        case .connection(let reason):
            String(localized: "Povezava z AudioVaultom ni uspela: \(reason)")
        case .invalidPage:
            String(localized: "Odgovora AudioVaulta ni bilo mogoče prebrati.")
        case .notAudio:
            String(localized: "AudioVault namesto zvoka ni vrnil uporabne datoteke. Naslov odpri na strani AudioVault.")
        case .tooLarge:
            String(localized: "Prenos presega varnostno omejitev velikosti.")
        case .notEnoughSpace:
            String(localized: "Na iPhonu ni dovolj prostora za ta prenos.")
        case .damagedPackage:
            String(localized: "Paket iz AudioVaulta je poškodovan ali ni podprt.")
        case .unsafePackage:
            String(localized: "Paket iz AudioVaulta ni varen za odpiranje, zato je bil zavrnjen.")
        case .noEpisodes:
            String(localized: "V tem paketu ni zvočnih posnetkov.")
        case .unsupportedAudio:
            String(localized: "iPhone ne podpira zapisa zvoka v tem prenosu.")
        case .dailyLimit:
            String(localized: "Dosežena je omejitev 25 prenosov v 24 urah. AudioVault ob preseženi omejitvi blokira račun. Poskusi pozneje.")
        case .cannotResume:
            String(localized: "Prenosa ni bilo mogoče nadaljevati. Ob novem poskusu se začne od začetka.")
        case .cannotStream, .severalRecordings:
            String(localized: "Sprotno predvajanje tega naslova ni mogoče. Prenesi ga za poslušanje.")
        case .keychain:
            String(localized: "Prijave ni bilo mogoče shraniti v Keychain.")
        }
    }

    /// True when nothing was sent, so AudioVault cannot count it.
    static func neverArrived(_ error: any Error) -> Bool {
        let codes: Set<URLError.Code> = [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive,
                                         .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost]
        guard let error = error as? URLError, codes.contains(error.code) else { return false }
        // A redirect means that AudioVault itself has already answered.
        return error.failingURL.map(VaultAddress.isTrusted) ?? true
    }

    static func from(_ error: any Error) -> VaultError {
        if let error = error as? VaultError { return error }
        if let error = error as? VaultInterruption { return from(error.reason) }
        if error is VaultSpool.PackageChanged { return .invalidPage }
        if let error = error as? URLError {
            return switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: .offline
            default: .connection(error.localizedDescription)
            }
        }
        if let error = error as? CocoaError, error.code == .fileWriteOutOfSpace {
            return .notEnoughSpace
        }
        return .connection(error.localizedDescription)
    }

    static func isCancellation(_ error: any Error) -> Bool {
        if let error = error as? VaultInterruption { return isCancellation(error.reason) }
        return error is CancellationError || (error as? URLError)?.code == .cancelled
    }
}
