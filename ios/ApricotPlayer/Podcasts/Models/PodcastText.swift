import Foundation

/// Readable episode facts. The string catalog holds the number forms of every language.
enum PodcastText {
    static func episodes(_ count: Int) -> String { String(localized: "\(count) epizod") }

    static func newEpisodes(_ count: Int) -> String { String(localized: "\(count) novih epizod") }

    static func lastEpisodes(_ count: Int) -> String { String(localized: "Zadnjih \(count) epizod") }

    static func unplayed(_ count: Int) -> String {
        String(localized: "\(count) neposlušanih", comment: "Unplayed podcast episodes")
    }

    static func subscriptions(_ count: Int) -> String {
        String(localized: "\(count) naročnin", comment: "Podcast subscriptions")
    }

    static func duration(_ seconds: Double, locale: Locale) -> String {
        let units: Set<Duration.UnitsFormatStyle.Unit> = seconds < 60 ? [.seconds] : [.hours, .minutes]
        return Duration.seconds(seconds).formatted(.units(allowed: units, width: .abbreviated).locale(locale))
    }

    static func date(_ date: Date, locale: Locale) -> String {
        date.formatted(.dateTime.day().month(.wide).year().locale(locale))
    }
}
