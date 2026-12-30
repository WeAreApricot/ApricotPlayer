import Foundation

/// Time and speed text for the screen and for VoiceOver.
enum PlaybackTime {
    static func clock(_ seconds: Double) -> String {
        let whole = wholeSeconds(seconds)
        return Duration.seconds(whole).formatted(.time(pattern: whole >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    static func spoken(_ seconds: Double) -> String {
        Duration.seconds(wholeSeconds(seconds)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }

    static func rate(_ rate: Double) -> String {
        let number = rate.formatted(.number.precision(.fractionLength(0...2)))
        return String(localized: "\(number)-krat", comment: "Playback speed. The placeholder is a number such as 1.25.")
    }

    private static func wholeSeconds(_ seconds: Double) -> Int {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int(min(seconds, 360_000_000))
    }
}
