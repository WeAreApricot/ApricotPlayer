import Foundation

/// Loudness data that other programs stored in a file's ReplayGain tags.
struct ReplayGain: Equatable, Sendable {
    /// Values outside this range come from damaged tags.
    private static let plausibleGain = -60.0...60.0
    private static let appliedGain = -30.0...15.0

    var trackGain: Double?
    var trackPeak: Double?
    var albumGain: Double?
    var albumPeak: Double?

    /// Accepts a plain tag name or one with a prefix, such as `com.apple.iTunes.replaygain_track_gain`.
    mutating func read(name: String, text: String) {
        let name = name.lowercased()
        if name.hasSuffix("replaygain_track_gain") {
            trackGain = Self.gain(text) ?? trackGain
        } else if name.hasSuffix("replaygain_track_peak") {
            trackPeak = Self.peak(text) ?? trackPeak
        } else if name.hasSuffix("replaygain_album_gain") {
            albumGain = Self.gain(text) ?? albumGain
        } else if name.hasSuffix("replaygain_album_peak") {
            albumPeak = Self.peak(text) ?? albumPeak
        }
    }

    /// The change to apply, or nil without usable tags. The other kind is used when the chosen one is missing.
    /// Raises the level only as far as the stored peak allows, and never without a known peak.
    func decibels(for mode: ReplayGainMode) -> Double? {
        let track = trackGain.map { ($0, trackPeak) }
        let album = albumGain.map { ($0, albumPeak) }
        let chosen: (gain: Double, peak: Double?)? = switch mode {
        case .off: nil
        case .track: track ?? album
        case .album: album ?? track
        }
        guard let chosen else { return nil }
        let ceiling = chosen.peak.map { -20 * log10($0) } ?? 0
        let gain = chosen.gain > 0 ? min(chosen.gain, max(ceiling, 0)) : chosen.gain
        return min(max(gain, Self.appliedGain.lowerBound), Self.appliedGain.upperBound)
    }

    private static func gain(_ text: String) -> Double? {
        var text = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix("db") { text = String(text.dropLast(2)) }
        guard let value = number(text), plausibleGain.contains(value) else { return nil }
        return value
    }

    private static func peak(_ text: String) -> Double? {
        guard let value = number(text), value > 0, value < 100 else { return nil }
        return value
    }

    private static func number(_ text: String) -> Double? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).replacing(",", with: ".")
        guard let value = Double(text), value.isFinite else { return nil }
        return value
    }
}
