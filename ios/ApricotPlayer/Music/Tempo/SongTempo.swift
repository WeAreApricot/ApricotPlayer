import Foundation

/// The tempo a recording has in lists.
struct SongTempo: Hashable, Sendable {
    let bpm: Double
    /// Only a tag names it, so it can be a multiple of the true one.
    var isApproximate = false

    var text: String {
        let number = Int(bpm.rounded())
        return isApproximate ? String(localized: "približno \(number) BPM") : String(localized: "\(number) BPM")
    }
}
