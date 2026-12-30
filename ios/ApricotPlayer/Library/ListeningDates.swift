import Foundation

/// Keep only each last listening date and one month of aggregate counts.
struct ListeningDates: Codable, Sendable {
    private var last: [String: Date] = [:]
    private var month: Date?
    private var plays: [String: Int] = [:]

    mutating func play(_ id: String, at date: Date) {
        if let month, !Calendar.current.isDate(month, equalTo: date, toGranularity: .month) {
            plays.removeAll()
        }
        month = date
        last[id] = date
        plays[id, default: 0] += 1
    }

    func monthCounts(at date: Date) -> [String: Int] {
        guard let month, Calendar.current.isDate(month, equalTo: date, toGranularity: .month) else { return [:] }
        return plays
    }

    func daysSince(at date: Date) -> [String: Int] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        return last.mapValues { max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: $0), to: today).day ?? 0) }
    }
}
