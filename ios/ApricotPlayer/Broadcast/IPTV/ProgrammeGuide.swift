import Foundation

struct ProgrammeGuide: Codable, Equatable, Sendable {
    /// By guide id, each in order of time.
    var programmes: [String: [Programme]] = [:]

    /// The end of a programme belongs to the next one.
    func nowNext(_ guideID: String, at date: Date) -> (now: Programme?, next: Programme?) {
        guard !guideID.isEmpty, let items = programmes[guideID] else { return (nil, nil) }
        return (items.first { $0.start <= date && date < $0.end }, items.first { $0.start > date })
    }

    func upcoming(_ guideID: String, after date: Date) -> [Programme] {
        (programmes[guideID] ?? []).filter { $0.end > date }
    }
}
