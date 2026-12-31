import Foundation

/// Reads the playlist files the desktop player reads.
enum PlaylistFileParser {
    static let maximumSize = 16 * 1024 * 1024

    static func parse(_ data: Data, fileExtension: String) throws -> PlaylistFile {
        guard data.count <= maximumSize else { throw PlaylistFileError.tooLarge }
        let file: PlaylistFile
        switch fileExtension.lowercased() {
        case "json": file = try DesktopPlaylist.read(data)
        case "xspf": file = try PlaylistXMLReader.read(data, entryTag: "track")
        case "asx": file = try PlaylistXMLReader.read(data, entryTag: "entry")
        case "m3u", "m3u8": file = try m3u(decode(data))
        case "pls": file = pls(try decode(data))
        case "cue": file = cue(try decode(data))
        default: throw PlaylistFileError.unknownFormat
        }
        guard !file.entries.isEmpty else { throw PlaylistFileError.empty }
        return file
    }

    /// Unicode with or without a mark, else the old Windows encoding.
    static func decode(_ data: Data) throws -> String {
        let text: String? = if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            String(data: data.dropFirst(3), encoding: .utf8)
        } else if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            String(data: data, encoding: .utf16)
        } else {
            String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
        }
        guard let text else { throw PlaylistFileError.unreadable }
        return text
    }

    private static func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func seconds(_ text: some StringProtocol) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    }

    private static func m3u(_ text: String) throws -> PlaylistFile {
        var file = PlaylistFile()
        var title = ""
        var duration: Double?
        for line in lines(text) {
            if line.hasPrefix("#EXT-X-") { throw PlaylistFileError.stream }
            if line.hasPrefix("#PLAYLIST:") {
                file.title = line.dropFirst("#PLAYLIST:".count).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("#EXTINF:") {
                let parts = line.dropFirst("#EXTINF:".count).split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
                duration = parts.first?.split(separator: " ").first.flatMap { seconds($0) }
                title = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
            } else if !line.hasPrefix("#") {
                file.entries.append(PlaylistFileEntry(location: line, title: title, duration: duration))
                title = ""
                duration = nil
            }
        }
        return file
    }

    private static func pls(_ text: String) -> PlaylistFile {
        var entries: [Int: PlaylistFileEntry] = [:]
        for line in lines(text) {
            guard let equals = line.firstIndex(of: "=") else { continue }
            let key = line[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            let name = key.prefix { $0.isLetter }
            guard let number = Int(key.dropFirst(name.count)) else { continue }
            switch name {
            case "file": entries[number, default: PlaylistFileEntry(location: "")].location = value
            case "title": entries[number, default: PlaylistFileEntry(location: "")].title = value
            case "length": entries[number, default: PlaylistFileEntry(location: "")].duration = seconds(value)
            default: continue
            }
        }
        return PlaylistFile(entries: entries.sorted { $0.key < $1.key }.map(\.value).filter { !$0.location.isEmpty })
    }

    /// A track of this app is always a whole file, so a sheet gives each audio
    /// file once instead of the same recording for every chapter.
    private static func cue(_ text: String) -> PlaylistFile {
        var file = PlaylistFile()
        var performer = ""
        var isInsideFile = false
        for line in lines(text) {
            let parts = line.split(separator: " ", maxSplits: 1)
            guard let command = parts.first?.uppercased(), parts.count == 2 else { continue }
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            switch command {
            case "FILE":
                isInsideFile = true
                let name = value.hasPrefix("\"")
                    ? String(value.dropFirst().prefix { $0 != "\"" })
                    : value.split(separator: " ").first.map(String.init) ?? ""
                if !name.isEmpty, !file.entries.contains(where: { $0.location == name }) {
                    file.entries.append(PlaylistFileEntry(location: name, subtitle: performer))
                }
            case "TITLE" where !isInsideFile: file.title = value.trimmingCharacters(in: ["\""])
            case "PERFORMER" where !isInsideFile: performer = value.trimmingCharacters(in: ["\""])
            default: continue
            }
        }
        if file.entries.count == 1, !file.title.isEmpty { file.entries[0].title = file.title }
        return file
    }
}
