import Foundation

/// What is remembered about the tempo of one track.
struct TempoRecord: Codable, Equatable, Sendable {
    /// Empty until the file is measured.
    var sections: [Double?] = []
    var named: Double?
    var fileDate: Date?
    /// Chosen or tapped by the listener. It counts before everything else.
    var chosen: Double?

    var tempo: SongTempo? {
        chosen.map { SongTempo(bpm: $0) } ?? TempoRules.sorting(sections, named: named)
    }
}
