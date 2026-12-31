import Foundation

/// The last errors as area, type and number. Texts of errors can name recordings and addresses, so they are never kept.
@MainActor
final class ErrorLog {
    enum Area: String, Codable { case playback, download, sharing, widget, backup, deletion }

    struct Entry: Codable, Equatable {
        var date: Date
        var area: Area
        var code: String
    }

    static let shared = ErrorLog()
    private static let limit = 50

    private(set) var entries: [Entry] = []
    private let file: URL

    init(file: URL = .applicationSupportDirectory.appending(path: "Diagnostics/errors.json")) {
        self.file = file
        entries = (try? JSONDecoder().decode([Entry].self, from: Data(contentsOf: file))) ?? []
    }

    func record(_ area: Area, _ error: any Error) { record(area, code: Self.code(of: error)) }

    func record(_ area: Area, code: String) {
        entries.append(Entry(date: .now, area: area, code: code))
        entries.removeFirst(max(entries.count - Self.limit, 0))
        // Without a log the app works the same.
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(entries).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func clear() {
        entries = []
        try? FileManager.default.removeItem(at: file)
    }

    /// Domain and number of the error and of the errors under it.
    static func code(of error: any Error) -> String {
        var parts: [String] = []
        var next: NSError? = error as NSError
        while let error = next, parts.count < 4 {
            parts.append("\(error.domain) \(error.code)")
            next = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return parts.joined(separator: " > ")
    }
}
