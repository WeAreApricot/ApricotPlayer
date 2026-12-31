import Foundation

/// The first stream of a station's .pls or .m3u file.
enum StationPlaylist {
    static func isPlaylist(_ url: URL) -> Bool {
        ["pls", "m3u"].contains(url.pathExtension.lowercased())
    }

    static func firstStream(in text: String) -> URL? {
        for line in text.split(whereSeparator: \.isNewline) {
            let line = String(line).trimmed
            if line.lowercased().hasPrefix("file"), let equals = line.firstIndex(of: "=") {
                if let url = URL.web(String(line[line.index(after: equals)...])) { return url }
            } else if !line.hasPrefix("#"), let url = URL.web(line) {
                return url
            }
        }
        return nil
    }
}
