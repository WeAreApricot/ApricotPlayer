import Foundation

/// Slovenian grammatical number and readable episode facts.
enum PodcastText {
    static func plural(_ count: Int, one: String, two: String, few: String, many: String) -> String {
        let form = switch count % 100 {
        case 1: one
        case 2: two
        case 3, 4: few
        default: many
        }
        return "\(count) \(form)"
    }

    static func episodes(_ count: Int) -> String {
        plural(count, one: "epizoda", two: "epizodi", few: "epizode", many: "epizod")
    }

    static func newEpisodes(_ count: Int) -> String {
        plural(count, one: "nova epizoda", two: "novi epizodi", few: "nove epizode", many: "novih epizod")
    }

    static func lastEpisodes(_ count: Int) -> String {
        switch count % 100 {
        case 1: String(localized: "Zadnjo \(count) epizodo")
        case 2: String(localized: "Zadnji \(count) epizodi")
        case 3, 4: String(localized: "Zadnje \(count) epizode")
        default: String(localized: "Zadnjih \(count) epizod")
        }
    }

    static func unplayed(_ count: Int) -> String {
        plural(count, one: "neposlušana", two: "neposlušani", few: "neposlušane", many: "neposlušanih")
    }

    static func subscriptions(_ count: Int) -> String {
        plural(count, one: "naročnina", two: "naročnini", few: "naročnine", many: "naročnin")
    }

    static func duration(_ seconds: Double, locale: Locale) -> String {
        let units: Set<Duration.UnitsFormatStyle.Unit> = seconds < 60 ? [.seconds] : [.hours, .minutes]
        return Duration.seconds(seconds).formatted(.units(allowed: units, width: .abbreviated).locale(locale))
    }

    static func date(_ date: Date, locale: Locale) -> String {
        date.formatted(.dateTime.day().month(.wide).year().locale(locale))
    }
}
