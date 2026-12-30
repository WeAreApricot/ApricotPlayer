import Foundation

struct PodcastImportSummary: Equatable, Sendable {
    var added = 0
    var existing = 0

    var message: String {
        existing == 0
            ? String(localized: "Uvoženo: \(PodcastText.subscriptions(added)).")
            : String(localized: "Uvoženo: \(PodcastText.subscriptions(added)). Že med naročninami: \(existing).")
    }
}
