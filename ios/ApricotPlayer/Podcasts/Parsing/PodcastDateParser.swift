import Foundation

/// Reads RFC 2822 and ISO 8601 dates, including common publisher mistakes.
struct PodcastDateParser {
    private let formatters: [DateFormatter]

    init() {
        formatters = ["d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss zzz", "d MMM yyyy HH:mm Z", "d MMM yyyy HH:mm zzz",
                      "d MMMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd"].map { format in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = .gmt
            formatter.dateFormat = format
            return formatter
        }
    }

    func date(_ value: String) -> Date? {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let date = try? Date(text, strategy: .iso8601) { return date }
        if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
        // The weekday is redundant and sometimes wrong or translated.
        if let comma = text.firstIndex(of: ",") {
            text = text[text.index(after: comma)...].trimmingCharacters(in: .whitespaces)
        }
        return formatters.lazy.compactMap { $0.date(from: text) }.first
    }
}
