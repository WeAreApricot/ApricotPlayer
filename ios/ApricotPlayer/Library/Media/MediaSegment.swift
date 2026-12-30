import Foundation

/// A part of an audio file in seconds. Without an end it lasts to the end of the file.
struct MediaSegment: Codable, Hashable, Sendable {
    var start: Double
    var end: Double?

    /// Converts a range inside this part to the timeline of the whole file.
    func range(from start: Double, to end: Double?) -> (start: Double, end: Double?) {
        let limit = end.map { self.start + $0 }
        return (self.start + start, [limit, self.end].compactMap(\.self).min())
    }
}
