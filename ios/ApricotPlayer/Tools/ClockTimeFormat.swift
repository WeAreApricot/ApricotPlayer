import Foundation

/// Formats seconds as `1:02:03,5`, with the decimal separator of the region, and accepts a comma or a period while editing.
struct ClockTimeFormat: ParseableFormatStyle {
    var parseStrategy: ClockTimeParser { ClockTimeParser() }

    func format(_ value: Double) -> String {
        let tenths = Int((max(0, value) * 10).rounded())
        let hours = tenths / 36_000
        let minutes = tenths / 600 % 60
        let seconds = tenths / 10 % 60
        let twoDigits = IntegerFormatStyle<Int>.number.precision(.integerLength(2)).locale(Locale(identifier: "en_US_POSIX"))
        var text = hours > 0
            ? "\(hours):\(minutes.formatted(twoDigits)):\(seconds.formatted(twoDigits))"
            : "\(minutes):\(seconds.formatted(twoDigits))"
        if tenths % 10 != 0 { text += "\(Locale.current.decimalSeparator ?? ",")\(tenths % 10)" }
        return text
    }
}
