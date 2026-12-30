import Foundation

enum DownloadText {
    static func files(_ count: Int) -> String { ToolText.files(count) }

    static func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

    static func summary(_ records: [DownloadRecord]) -> String {
        let bytes = records.reduce(0) { $0 + ($1.byteCount ?? 0) }
        return String(localized: "\(files(records.count)), \(size(bytes))")
    }

    static func removed(_ count: Int) -> String { String(localized: "Odstranjeno: \(files(count))") }
}
