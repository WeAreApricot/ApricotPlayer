import Foundation

/// Finds the playable track for an entry of a playlist file: one the library
/// already knows, a web address, or a file in this app's Documents.
struct PlaylistEntryResolver {
    private let folder: URL
    private let documents: URL
    private let exists: (URL) -> Bool
    private var byAddress: [String: Track] = [:]
    private var byPath: [String: Track] = [:]
    private var byName: [String: [Track]] = [:]

    init(known: [Track], folder: URL, documents: URL = .documentsDirectory,
         exists: @escaping (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }) {
        self.folder = folder
        self.documents = documents
        self.exists = exists
        for track in known {
            guard track.url.isFileURL else {
                // A private channel must not be found by its address.
                if track.kind != .iptv, byAddress[track.url.absoluteString] == nil { byAddress[track.url.absoluteString] = track }
                continue
            }
            if let path = PlaylistLocation.documentsPath(track.url), byPath[path] == nil { byPath[path] = track }
            // Imported files get a new name on disk; the title keeps the old one.
            for name in Set([track.url.lastPathComponent, "\(track.title).\(track.url.pathExtension)"]) {
                byName[name.lowercased(), default: []].append(track)
            }
        }
    }

    func track(for entry: PlaylistFileEntry) -> Track? {
        let location = entry.location.trimmingCharacters(in: CharacterSet(charactersIn: "\"").union(.whitespaces))
        guard !location.isEmpty else { return nil }
        if location.contains("://"), !location.lowercased().hasPrefix("file://") { return web(location, entry) }
        return file(location, entry)
    }

    private func web(_ location: String, _ entry: PlaylistFileEntry) -> Track? {
        guard let url = URL(string: location), PlaylistLocation.isPublicWeb(url), !needsAccount(url) else { return nil }
        if let known = byAddress[url.absoluteString] { return known }
        let name = url.lastPathComponent
        let title = entry.title.isEmpty ? (name.isEmpty || name == "/" ? url.host() ?? "" : name) : entry.title
        return Track(title: title, url: url, subtitle: entry.subtitle, kind: entry.kind ?? .direct,
                     id: entry.kind == nil ? nil : entry.id, duration: entry.duration, artwork: entry.artwork)
    }

    private func file(_ location: String, _ entry: PlaylistFileEntry) -> Track? {
        let path = if location.lowercased().hasPrefix("file://") {
            URL(string: location)?.path(percentEncoded: false) ?? location
        } else {
            (entry.isReference ? location.removingPercentEncoding ?? location : location).replacing("\\", with: "/")
        }
        for candidate in candidates(path) {
            guard let relative = inside(candidate) else { continue }
            if let known = byPath[relative] { return known }
            guard exists(candidate) else { continue }
            let title = entry.title.isEmpty ? candidate.deletingPathExtension().lastPathComponent : entry.title
            return Track(title: title, url: candidate, subtitle: entry.subtitle, kind: .file, id: "local:\(relative)", duration: entry.duration)
        }
        // Two files with one name: guessing could play the wrong one.
        let named = byName[(path as NSString).lastPathComponent.lowercased()] ?? []
        return Set(named.map(\.id)).count == 1 ? named.first : nil
    }

    private func candidates(_ path: String) -> [URL] {
        if path.hasPrefix("/") {
            let url = URL(filePath: path)
            let moved = PlaylistLocation.documentsPath(url).map { documents.appending(path: $0) }
            return [url, moved].compactMap(\.self)
        }
        return [folder.appending(path: path), documents.appending(path: path)]
    }

    /// The path inside Documents; `nil` for a file elsewhere, also through "..".
    private func inside(_ url: URL) -> String? {
        let root = documents.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let parts = url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        guard parts.count > root.count, parts.starts(with: root) else { return nil }
        return parts.dropFirst(root.count).joined(separator: "/")
    }

    /// Pages of these services are not media and this app does not open them.
    private func needsAccount(_ url: URL) -> Bool {
        let host = url.host()?.lowercased() ?? ""
        return ["youtube.com", "youtu.be", "spotify.com", "soundcloud.com"].contains { host == $0 || host.hasSuffix(".\($0)") }
    }
}
