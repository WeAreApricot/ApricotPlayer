import Foundation

struct PodcastRefreshSummary: Equatable, Sendable {
    var newEpisodes = 0
    var failures = 0

    var message: String {
        let news = newEpisodes == 0
            ? String(localized: "Ni novih epizod.")
            : String(localized: "Osveženo: \(PodcastText.newEpisodes(newEpisodes)).")
        return failures == 0 ? news : news + " " + String(localized: "Neuspešno osveženi viri: \(failures).")
    }
}
