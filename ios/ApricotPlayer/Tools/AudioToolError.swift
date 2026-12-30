import Foundation

enum AudioToolError: LocalizedError, Equatable {
    case unreadable
    case empty
    case invalidRange
    case renderFailed
    case tooLarge
    case notEnoughSpace
    case noAudioFiles
    case invalidTranscript
    case microphoneUnavailable

    var errorDescription: String? {
        switch self {
        case .unreadable: String(localized: "Datoteke ni mogoče odpreti. Morda je zaščitena ali v nepodprtem formatu.")
        case .empty: String(localized: "V datoteki ni zvoka.")
        case .invalidRange: String(localized: "Konec mora biti za začetkom in znotraj posnetka.")
        case .renderFailed: String(localized: "Obdelava zvoka ni uspela. Izvirnik je ostal nespremenjen.")
        case .tooLarge: String(localized: "Rezultat bi presegel 4 GB, kolikor podpira izbrani format. Izberi FLAC ali M4A.")
        case .notEnoughSpace: String(localized: "Na napravi ni dovolj prostora za rezultat.")
        case .noAudioFiles: String(localized: "V izbrani mapi ni podprtih zvočnih datotek.")
        case .invalidTranscript: String(localized: "V datoteki ni veljavnih časovnih oznak SRT ali VTT.")
        case .microphoneUnavailable: String(localized: "Snemanja ni mogoče začeti. Mikrofon morda uporablja druga aplikacija.")
        }
    }
}
