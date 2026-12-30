import Foundation

/// Reads SubRip and WebVTT, including files with small mistakes that players usually accept.
enum TranscriptParser {
    static func parse(_ data: Data) throws -> [TranscriptCue] {
        guard let text = decode(data) else { throw AudioToolError.invalidTranscript }
        return try parse(text)
    }

    static func parse(_ text: String) throws -> [TranscriptCue] {
        let lines = text.replacing("\r\n", with: "\n").replacing("\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
        var found: [(start: Double, end: Double, text: String)] = []
        var index = 0
        while index < lines.count {
            guard let times = timeRange(in: lines[index]) else {
                index += 1
                continue
            }
            index += 1
            var content: [Substring] = []
            while index < lines.count, !lines[index].allSatisfy(\.isWhitespace) {
                if timeRange(in: lines[index]) != nil {
                    // A blank line is missing. The number above this line belongs to the next cue.
                    if let last = content.last, Int(last.trimmingCharacters(in: .whitespaces)) != nil { content.removeLast() }
                    break
                }
                content.append(lines[index])
                index += 1
            }
            let clean = plainText(content.joined(separator: " "))
            if !clean.isEmpty, times.end > times.start {
                found.append((times.start, times.end, clean))
            }
        }
        guard !found.isEmpty else { throw AudioToolError.invalidTranscript }
        return found.enumerated()
            .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .enumerated()
            .map { TranscriptCue(id: $0.offset, start: $0.element.element.start, end: $0.element.element.end, text: $0.element.element.text) }
    }

    /// The most recently started cue that still applies at the given time.
    static func activeCue(at seconds: Double, in cues: [TranscriptCue]) -> TranscriptCue? {
        var low = 0
        var high = cues.count
        while low < high {
            let middle = (low + high) / 2
            if cues[middle].start <= seconds { low = middle + 1 } else { high = middle }
        }
        guard low > 0, seconds < cues[low - 1].end else { return nil }
        return cues[low - 1]
    }

    static func decode(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        if let text = String(data: data, encoding: .utf8) {
            return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        }
        // Older Slovenian subtitles are usually saved in this Windows encoding.
        return String(data: data, encoding: .windowsCP1250)
    }

    private static func timeRange(in line: Substring) -> (start: Double, end: Double)? {
        guard let arrow = line.firstRange(of: "-->"),
              let start = seconds(line[..<arrow.lowerBound].trimmingCharacters(in: .whitespaces)),
              // WebVTT can place cue settings after the end time.
              let endText = line[arrow.upperBound...].split(whereSeparator: \.isWhitespace).first,
              let end = seconds(String(endText))
        else { return nil }
        return (start, end)
    }

    private static func seconds(_ text: String) -> Double? {
        let parts = text.replacing(",", with: ".").split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        var total = 0.0
        for part in parts {
            guard let number = Double(part), number.isFinite, number >= 0 else { return nil }
            total = total * 60 + number
        }
        return total
    }

    private static func plainText(_ text: String) -> String {
        text
            .replacing(#/<v(?:\.[^\s>]*)?\s+([^>]+)>/#) { "\($0.output.1): " }
            .replacing(#/<\/?[A-Za-z0-9][^>]*>/#, with: "")
            .replacing(#/\{\\[^}]*\}/#, with: "")
            .replacing("&nbsp;", with: " ")
            .replacing("&lrm;", with: "")
            .replacing("&rlm;", with: "")
            .replacing("&lt;", with: "<")
            .replacing("&gt;", with: ">")
            .replacing("&amp;", with: "&")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
