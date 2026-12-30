import Foundation

/// The tracks of a CUE sheet, with their place inside one or more audio files.
struct CueSheet: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        var file: String
        var number: Int
        var title: String
        var performer: String
        var segment: MediaSegment
    }

    static let maximumSize = 1_000_000

    var title = ""
    var performer = ""
    var entries: [Entry] = []

    static func read(_ url: URL) throws -> CueSheet {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maximumSize, let text = TranscriptParser.decode(try Data(contentsOf: url)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return parse(text)
    }

    /// Entries with a time that does not follow the previous one are left out, as they could never play.
    static func parse(_ text: String) -> CueSheet {
        var sheet = CueSheet()
        var file = ""
        var number: Int?
        var title = ""
        var performer = ""
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.trimmingCharacters(in: .whitespaces).split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2 else { continue }
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            switch parts[0].uppercased() {
            case "FILE":
                file = value.hasPrefix("\"")
                    ? String(value.dropFirst().prefix { $0 != "\"" })
                    // Without quotes only the last word is the type.
                    : value.split(separator: " ").dropLast().joined(separator: " ")
                number = nil
            case "TRACK":
                number = value.split(separator: " ").first.flatMap { Int($0) }
                title = ""
                performer = ""
            case "TITLE":
                if number == nil, file.isEmpty { sheet.title = unquoted(value) } else { title = unquoted(value) }
            case "PERFORMER":
                if number == nil, file.isEmpty { sheet.performer = unquoted(value) } else { performer = unquoted(value) }
            case "INDEX":
                let index = value.split(whereSeparator: \.isWhitespace)
                guard let number, !file.isEmpty, index.count == 2, Int(index[0]) == 1, let start = time(index[1]) else { continue }
                if let last = sheet.entries.last, last.file == file {
                    guard start > last.segment.start else { continue }
                    sheet.entries[sheet.entries.count - 1].segment.end = start
                }
                sheet.entries.append(Entry(
                    file: file, number: number, title: title,
                    performer: performer.isEmpty ? sheet.performer : performer, segment: MediaSegment(start: start)
                ))
            default: continue
            }
        }
        return sheet
    }

    /// Finds the audio of an entry among file names of the same folder. A sheet often names the WAV
    /// that was later converted, so the same name with another extension is accepted.
    static func match(_ file: String, in names: [String]) -> String? {
        let wanted = (file.replacing("\\", with: "/") as NSString).lastPathComponent
        let stem = (wanted as NSString).deletingPathExtension
        return names.first { $0.compare(wanted, options: .caseInsensitive) == .orderedSame }
            ?? names.first { ($0 as NSString).deletingPathExtension.compare(stem, options: .caseInsensitive) == .orderedSame }
    }

    /// The tracks of this sheet, made from the tracks of whole files.
    func tracks(whole: (String) -> Track?) -> [Track] {
        entries.compactMap { entry in
            guard var track = whole(entry.file) else { return nil }
            let length = track.duration
            track.id += "#cue:\(entry.number)"
            track.title = entry.title.isEmpty ? String(localized: "Skladba \(entry.number)") : entry.title
            if !entry.performer.isEmpty {
                track.subtitle = entry.performer
                track.tags = track.tags ?? MediaTags()
                track.tags?.artist = entry.performer
            }
            if !title.isEmpty {
                track.tags = track.tags ?? MediaTags()
                track.tags?.album = title
                if !performer.isEmpty { track.tags?.albumArtist = performer }
            }
            track.tags?.number = entry.number
            track.segment = entry.segment
            track.duration = (entry.segment.end ?? length).map { max($0 - entry.segment.start, 0) }
            return track
        }
    }

    private static func unquoted(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: "\"").union(.whitespaces))
    }

    /// Minutes, seconds and frames, of which there are 75 in a second.
    private static func time(_ text: Substring) -> Double? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3, parts[0] >= 0, (0..<60).contains(parts[1]), (0..<75).contains(parts[2]) else { return nil }
        return Double(parts[0] * 60 + parts[1]) + Double(parts[2]) / 75
    }
}
