import Foundation

/// A persisted reason why a download needs the listener's attention.
enum DownloadFailure: String, Codable, Error, Sendable, CaseIterable {
    case unsupportedSource
    case liveStream
    case alreadyLocal
    case offline
    case accessDenied
    case notFound
    case server
    case insecureConnection
    case insufficientSpace
    case invalidMedia
    case hlsUnavailable
    case interrupted
    case missingFile
    case storage
    case unknown

    /// Repeating the same request cannot help with these reasons.
    var canRetry: Bool {
        switch self {
        case .unsupportedSource, .liveStream, .alreadyLocal, .insecureConnection, .hlsUnavailable: false
        default: true
        }
    }

    var explanation: LocalizedStringResource {
        switch self {
        case .unsupportedSource: "Tega vira ni mogoče prenesti."
        case .liveStream: "Vsebine v živo ni mogoče prenesti."
        case .alreadyLocal: "Datoteka je že na napravi."
        case .offline: "Ni povezave ali strežnik ni dosegljiv. Preveri povezavo in poskusi znova."
        case .accessDenied: "Strežnik ne dovoli prenosa te vsebine."
        case .notFound: "Datoteke na strežniku ni več."
        case .server: "Strežnik je vrnil napako. Poskusi znova pozneje."
        case .insecureConnection: "Varne povezave s strežnikom ni bilo mogoče vzpostaviti."
        case .insufficientSpace: "Na napravi ni dovolj prostora. Sprosti prostor in poskusi znova."
        case .invalidMedia: "Prenesena vsebina ni datoteka, ki bi jo bilo mogoče predvajati."
        case .hlsUnavailable: "Prenos tokov HLS na tej napravi ni na voljo."
        case .interrupted: "Prenos je bil prekinjen. Poskusi znova."
        case .missingFile: "Prenesene datoteke ni več na napravi. Prenesi jo znova."
        case .storage: "Datoteke ni bilo mogoče shraniti."
        case .unknown: "Prenos ni uspel. Poskusi znova."
        }
    }

    init(statusCode: Int) {
        self = switch statusCode {
        case 401, 403, 407, 451: .accessDenied
        case 404, 410: .notFound
        default: .server
        }
    }

    init(_ error: any Error) {
        let error = error as NSError
        if let failure = Self.fileFailure(error) {
            self = failure
            return
        }
        guard error.domain == NSURLErrorDomain else {
            self = .unknown
            return
        }
        self = switch URLError.Code(rawValue: error.code) {
        case .cancelled, .backgroundSessionWasDisconnected, .backgroundSessionInUseByAnotherProcess: .interrupted
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .callIsActive: .offline
        case .appTransportSecurityRequiresSecureConnection, .secureConnectionFailed, .serverCertificateUntrusted,
             .serverCertificateHasBadDate, .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot: .insecureConnection
        case .userAuthenticationRequired, .noPermissionsToReadFile: .accessDenied
        case .fileDoesNotExist, .resourceUnavailable: .notFound
        case .badServerResponse, .httpTooManyRedirects, .redirectToNonExistentLocation: .server
        case .unsupportedURL, .badURL: .unsupportedSource
        case .cannotCreateFile, .cannotWriteToFile, .cannotMoveFile, .cannotOpenFile, .cannotCloseFile: .storage
        default: .unknown
        }
    }

    /// A full disk can hide below a URL loading or AVFoundation error.
    private static func fileFailure(_ error: NSError) -> DownloadFailure? {
        if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) { return .insufficientSpace }
        if error.domain == NSCocoaErrorDomain {
            return error.code == CocoaError.fileWriteOutOfSpace.rawValue ? .insufficientSpace : .storage
        }
        guard let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError else { return nil }
        return fileFailure(underlying) == .insufficientSpace ? .insufficientSpace : nil
    }
}
