import Foundation

enum DownloadText {
    static func files(_ count: Int) -> String {
        switch count % 100 {
        case 1: String(localized: "\(count) datoteka")
        case 2: String(localized: "\(count) datoteki")
        case 3, 4: String(localized: "\(count) datoteke")
        default: String(localized: "\(count) datotek")
        }
    }

    static func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

    static func summary(_ records: [DownloadRecord]) -> String {
        let bytes = records.reduce(0) { $0 + ($1.byteCount ?? 0) }
        return String(localized: "\(files(records.count)), \(size(bytes))")
    }

    static func removed(_ count: Int) -> String { String(localized: "Odstranjeno: \(files(count))") }
}
