import Foundation

/// Joins recognized words into lines that are short enough to listen to and to search.
struct CueBuilder {
    static let maximumLength = 84
    static let maximumDuration = 7.0
    /// A pause this long starts a new line.
    static let pause = 0.8

    static func cues(from words: [SpokenWord]) -> [TranscriptCue] {
        var lines: [SpokenWord] = []
        var current: SpokenWord?
        for word in words.sorted(by: { $0.start < $1.start }) {
            let text = word.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !text.isEmpty else { continue }
            guard var line = current else {
                current = SpokenWord(text: text, start: word.start, end: word.end)
                continue
            }
            let endsSentence = line.text.last.map { ".?!…".contains($0) } ?? false
            // A full stop after one or two words is more often an abbreviation or a number.
            let isComplete = endsSentence && line.text.count >= 20
            if isComplete || word.start - line.end >= pause || line.text.count + text.count >= maximumLength
                || word.end - line.start > maximumDuration {
                lines.append(line)
                current = SpokenWord(text: text, start: word.start, end: word.end)
            } else {
                // Punctuation can arrive as a piece of its own.
                let isPunctuation = text.allSatisfy(\.isPunctuation)
                line.text += isPunctuation ? text : " " + text
                line.end = max(line.end, word.end)
                current = line
            }
        }
        if let current { lines.append(current) }
        return lines.enumerated().map { index, line in
            // A line of no length would be dropped when the transcript is read again.
            TranscriptCue(id: index, start: line.start, end: max(line.end, line.start + 0.1), text: line.text)
        }
    }
}
