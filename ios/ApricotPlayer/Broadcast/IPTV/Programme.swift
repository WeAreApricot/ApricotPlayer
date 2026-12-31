import Foundation

struct Programme: Codable, Equatable, Identifiable, Sendable {
    var title: String
    var details: String
    var start: Date
    var end: Date

    var id: Date { start }

    var hours: String {
        (start..<max(start, end)).formatted(.interval.hour().minute())
    }
}
