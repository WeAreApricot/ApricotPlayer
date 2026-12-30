import Foundation

/// Times and amounts as they are shown and as VoiceOver should say them.
enum ToolText {
    static func clock(_ seconds: Double) -> String {
        ClockTimeFormat().format(seconds)
    }

    static func spokenTime(_ seconds: Double) -> String {
        let hasFraction = seconds.rounded() != seconds
        return Duration.milliseconds(Int64((max(0, seconds) * 1_000).rounded())).formatted(
            .units(
                allowed: [.hours, .minutes, .seconds],
                width: .wide,
                zeroValueUnits: .hide,
                fractionalPart: hasFraction ? .show(length: 1) : .hide
            )
            .locale(Locale(identifier: "sl_SI"))
        )
    }

    static func decibels(_ value: Double) -> String {
        signed(value, one: "decibel", two: "decibela", few: "decibeli", many: "decibelov")
    }

    static func semitones(_ value: Double) -> String {
        signed(value, one: "polton", two: "poltona", few: "poltoni", many: "poltonov")
    }

    /// Slovenian distinguishes one, two, three or four, and more.
    static func plural(_ count: Int, one: String, two: String, few: String, many: String) -> String {
        switch abs(count) % 100 {
        case 1: one
        case 2: two
        case 3, 4: few
        default: many
        }
    }

    static func files(_ count: Int) -> String {
        "\(count) \(plural(count, one: "datoteka", two: "datoteki", few: "datoteke", many: "datotek"))"
    }

    private static func signed(_ value: Double, one: String, two: String, few: String, many: String) -> String {
        let number = Int(value.rounded())
        let unit = plural(number, one: one, two: two, few: few, many: many)
        return switch number {
        case 0: "0 \(unit)"
        case ..<0: "minus \(-number) \(unit)"
        default: "plus \(number) \(unit)"
        }
    }
}
