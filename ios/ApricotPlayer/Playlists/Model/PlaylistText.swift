import Foundation

/// Slovenian wording with the right number form.
enum PlaylistText {
    static func tracks(_ count: Int) -> String {
        switch form(count) {
        case .one: String(localized: "\(count) posnetek")
        case .two: String(localized: "\(count) posnetka")
        case .few: String(localized: "\(count) posnetki")
        case .many: String(localized: "\(count) posnetkov")
        }
    }

    /// The same words as the object of a sentence, as in "Dodaj 1 posnetek".
    static func tracksObject(_ count: Int) -> String {
        switch form(count) {
        case .one: String(localized: "\(count) posnetek")
        case .two: String(localized: "\(count) posnetka")
        case .few: String(localized: "\(count) posnetke")
        case .many: String(localized: "\(count) posnetkov")
        }
    }

    /// How many tracks there are and how long they last, when that is known.
    static func summary(_ tracks: [Track]) -> String {
        let durations = tracks.compactMap(\.duration).filter { $0.isFinite && $0 > 0 }
        let total = durations.reduce(0, +)
        guard total >= 60, total < 1e9 else { return self.tracks(tracks.count) }
        let text = Duration.seconds(total).formatted(
            .units(allowed: [.hours, .minutes], width: .wide).locale(Locale(identifier: "sl"))
        )
        let isComplete = durations.count == tracks.count
        let count = self.tracks(tracks.count)
        return isComplete ? String(localized: "\(count), \(text)") : String(localized: "\(count), najmanj \(text)")
    }

    static func moved(to index: Int, of count: Int) -> String {
        String(localized: "Premaknjeno na mesto \(index + 1) od \(count)")
    }

    private enum Form { case one, two, few, many }

    private static func form(_ count: Int) -> Form {
        switch count % 100 {
        case 1: .one
        case 2: .two
        case 3, 4: .few
        default: .many
        }
    }
}
