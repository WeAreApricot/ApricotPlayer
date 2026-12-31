import Foundation

/// Decides which tempo a recording has from sections measured on their own.
/// The limits are the same as on the computer, so both sort a song alike.
enum TempoRules {
    static let possible = 40.0...250.0
    /// How far two measurements of the same tempo may be apart.
    private static let tolerance = 0.04
    /// Slower measurements often heard only every second beat.
    private static let doubtful = 70.0
    private static let unlikely = 60.0

    static func isSame(_ first: Double, _ second: Double) -> Bool {
        abs(first - second) <= max(first, second) * tolerance
    }

    /// What a measured section most likely means. `named` is the tempo from the tag.
    /// `nil` when it is too slow to be true and the tag does not explain it.
    static func likely(_ measured: Double, named: Double?) -> Double? {
        guard measured < doubtful else { return measured }
        guard let named else { return measured < unlikely ? measured * 2 : measured }
        if isSame(measured, named) { return measured }
        if isSame(measured * 2, named) || isSame(measured * 4, named) { return measured * 2 }
        // Three named beats to one are a slow song in triplets.
        let isTriplet = measured >= 50 && isSame(measured * 3, named)
        return measured >= unlikely || isTriplet ? measured : nil
    }

    /// What two sections agree on, otherwise one section that agrees with the tag.
    static func agreed(_ sections: [Double?], named: Double?) -> Double? {
        let measured = likelyTempos(sections, named: named)
        var closest: (first: Double, second: Double)?
        for (index, first) in measured.enumerated() {
            for second in measured.dropFirst(index + 1) where isSame(first, second) {
                if let known = closest, abs(known.first - known.second) <= abs(first - second) { continue }
                closest = (first, second)
            }
        }
        if let closest { return (closest.first + closest.second) / 2 }
        guard let named else { return nil }
        return measured.first { isSame($0, named) }
    }

    /// The tempo for sorting. A recording that cannot be measured clearly still gets a place by its tag.
    static func sorting(_ sections: [Double?], named: Double?) -> SongTempo? {
        if let bpm = agreed(sections, named: named) { return SongTempo(bpm: bpm) }
        return named.map { SongTempo(bpm: $0, isApproximate: true) }
    }

    /// Everything the recording may have, the most likely first: other sections, the tag, then twice and half.
    static func choices(_ sections: [Double?], named: Double?, now: Double?) -> [TempoChoice] {
        var choices: [TempoChoice] = []
        func add(_ bpm: Double, _ origin: TempoChoice.Origin) {
            if !choices.contains(where: { isSame($0.bpm, bpm) }) { choices.append(TempoChoice(bpm: bpm, origin: origin)) }
        }
        if let bpm = agreed(sections, named: named) { add(bpm, .agreed) }
        for bpm in likelyTempos(sections, named: named) { add(bpm, .section) }
        if let named { add(named, .named) }
        if choices.isEmpty, let now { add(now, .known) }
        guard let first = choices.first?.bpm else { return [] }
        // A slow tempo is more often half of the true one, a fast one twice it.
        let multiples: [(Double, TempoChoice.Origin)] = first < 110
            ? [(first * 2, .double), (first / 2, .half)]
            : [(first / 2, .half), (first * 2, .double)]
        for (bpm, origin) in multiples where possible.contains(bpm) { add(bpm, origin) }
        return choices
    }

    /// The next possible tempo when `now` is wrong. Asking again finally returns to the first one.
    static func next(after now: Double?, sections: [Double?], named: Double?) -> Double? {
        let tempos = choices(sections, named: named, now: now).map(\.bpm)
        guard let now else { return tempos.first }
        let place = tempos.firstIndex { isSame($0, now) }
        guard !tempos.isEmpty else { return nil }
        let next = tempos[place.map { ($0 + 1) % tempos.count } ?? 0]
        return isSame(next, now) ? nil : next
    }

    private static func likelyTempos(_ sections: [Double?], named: Double?) -> [Double] {
        sections.compactMap { $0 }.compactMap { likely($0, named: named) }
    }
}
