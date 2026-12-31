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
        )
    }

    static func decibels(_ value: Double) -> String {
        let number = Int(value.rounded())
        return switch number {
        case 0: String(localized: "\(number) decibelov")
        case ..<0: String(localized: "minus \(-number) decibelov")
        default: String(localized: "plus \(number) decibelov")
        }
    }

    static func semitones(_ value: Double) -> String {
        let number = Int(value.rounded())
        return switch number {
        case 0: String(localized: "\(number) poltonov")
        case ..<0: String(localized: "minus \(-number) poltonov")
        default: String(localized: "plus \(number) poltonov")
        }
    }

    static func files(_ count: Int) -> String { String(localized: "\(count) datotek") }
}
