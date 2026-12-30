import Foundation

struct ClockTimeParser: ParseStrategy {
    func parse(_ value: String) throws -> Double {
        let parts = value.trimmingCharacters(in: .whitespaces)
            .replacing(",", with: ".")
            .split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { throw CocoaError(.formatting) }
        return try parts.reduce(0) { total, part in
            guard let number = Double(part), number.isFinite, number >= 0 else { throw CocoaError(.formatting) }
            return total * 60 + number
        }
    }
}
