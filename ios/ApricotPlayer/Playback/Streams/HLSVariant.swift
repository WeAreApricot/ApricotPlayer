import Foundation

/// iOS plays live television as HLS, but lists often name the MPEG-TS address.
/// Providers offer both under addresses that differ in a known way.
enum HLSVariant {
    /// The lists of every quality, sound and subtitle that a main list names.
    static func lists(in text: String, at address: URL) -> [URL] {
        guard text.contains("#EXT-X-STREAM-INF") else { return [] }
        var found: [URL] = []
        for line in text.split(whereSeparator: \.isNewline).map({ String($0).trimmed }) where !line.isEmpty {
            let entry = line.hasPrefix("#") ? line.firstMatch(of: /URI="([^"]+)"/).map { String($0.output.1) } : line
            guard let entry, let url = URL(string: entry, relativeTo: address)?.absoluteURL, !found.contains(url) else { continue }
            found.append(url)
        }
        return found
    }

    static func candidates(for url: URL) -> [URL] {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return [] }
        let path = parts.percentEncodedPath
        var segments = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst().map(String.init)
        guard let last = segments.last else { return [] }
        let name = last.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let isTS = name.count > 1 && name.last?.lowercased() == "ts"
        var paths: [String] = []
        if url.hasXtreamLogin, isTS || name.count == 1, !segments.contains(where: { ["movie", "series"].contains($0) }) {
            // The short form /USER/PASS/123 means the same as /live/USER/PASS/123.ts.
            segments[segments.count - 1] = "\(name[0]).m3u8"
            if segments.count == 3 { segments.insert("live", at: 0) }
            paths.append("/" + segments.joined(separator: "/"))
        } else if isTS {
            paths.append(String(path.dropLast(3)) + ".m3u8")
        } else if last == "mpegts" {
            paths.append(String(path.dropLast(last.count)) + "index.m3u8")
        }
        return paths.compactMap {
            parts.percentEncodedPath = $0
            return parts.url
        }
    }
}
