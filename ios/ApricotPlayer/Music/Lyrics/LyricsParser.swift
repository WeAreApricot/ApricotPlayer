import Foundation

/// Reads LRC and plain text.
enum LyricsParser {
    static func parse(_ text: String) -> [LyricsLine] {
        var timed: [(seconds: Double, text: String)] = []
        var plain: [String] = []
        var offset = 0.0
        for raw in text.split(whereSeparator: \.isNewline) {
            var line = raw.drop(while: \.isWhitespace)
            var times: [Double] = []
            // One line of a chorus can have several times.
            while let match = line.prefixMatch(of: /\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]\s*/),
                  let minutes = Double(match.output.1),
                  let seconds = Double(match.output.2.replacing(":", with: ".")) {
                times.append(minutes * 60 + seconds)
                line = line[match.range.upperBound...]
            }
            if times.isEmpty, let tag = line.wholeMatch(of: /\[([A-Za-z#]+):(.*)\]\s*/) {
                // Tags such as the author are not part of the lyrics. A positive offset shows lines sooner.
                if tag.output.1.lowercased() == "offset", let value = Double(tag.output.2.trimmingCharacters(in: .whitespaces)) {
                    offset = value / 1000
                }
                continue
            }
            // Times of single words.
            let clean = line.replacing(/<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>/, with: "").trimmingCharacters(in: .whitespaces)
            guard !clean.isEmpty else { continue }
            if times.isEmpty { plain.append(clean) } else { timed += times.map { ($0, clean) } }
        }
        guard !timed.isEmpty else {
            return plain.enumerated().map { LyricsLine(id: $0.offset, seconds: nil, text: $0.element) }
        }
        return timed.enumerated()
            .sorted { ($0.element.seconds, $0.offset) < ($1.element.seconds, $1.offset) }
            .enumerated()
            .map { LyricsLine(id: $0.offset, seconds: max($0.element.element.seconds - offset, 0), text: $0.element.element.text) }
    }

    /// The line that started last.
    static func current(at seconds: Double, in lines: [LyricsLine]) -> LyricsLine? {
        guard seconds.isFinite else { return nil }
        return lines.last { $0.seconds.map { $0 <= seconds } ?? false }
    }
}
