import Foundation
import UniformTypeIdentifiers

enum MediaImport {
    static func direct(_ input: String, name: String) -> Track? {
        guard let url = URL(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.isWebAddress, url.isSecure || !url.holdsCredentials, let host = url.host()?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil,
              !["youtube.com", "youtu.be", "spotify.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { return nil }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = url.lastPathComponent
        return Track(title: title.isEmpty ? (fallback.isEmpty || fallback == "/" ? host : fallback) : title, url: url, subtitle: host)
    }

    static func isMedia(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .audio) || type.conforms(to: .movie)
    }

    static func isCueSheet(_ url: URL) -> Bool { url.pathExtension.lowercased() == "cue" }

    /// Copies files into the app and reads their tags. An error removes everything copied so far.
    @concurrent
    static func copy(_ urls: [URL], into documents: URL = .documentsDirectory) async throws -> [Track] {
        let manager = FileManager.default
        var copies = [(source: URL, copy: URL)]()
        var sheets = [URL: CueSheet]()
        var created = [URL]()
        var completed = false
        defer {
            if !completed {
                for url in created { try? manager.removeItem(at: url) }
            }
        }
        let directory = documents.appending(path: "Media")
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        for source in urls {
            let access = source.startAccessingSecurityScopedResource()
            defer { if access { source.stopAccessingSecurityScopedResource() } }
            for item in try files(at: source) {
                try Task.checkCancellation()
                if isCueSheet(item) {
                    sheets[item] = try? CueSheet.read(item)
                    continue
                }
                let destination: URL
                if item.standardizedFileURL.path.hasPrefix(documents.standardizedFileURL.path + "/") {
                    destination = item
                } else {
                    destination = directory.appending(component: UUID().uuidString + "." + item.pathExtension)
                    try manager.copyItem(at: item, to: destination)
                    created.append(destination)
                    if let lyrics = LyricsStore.copySidecar(of: item, to: destination) { created.append(lyrics) }
                }
                copies.append((item, destination))
            }
        }
        var tracks = [Track]()
        for (source, copy) in copies {
            try Task.checkCancellation()
            tracks.append(await track(at: copy, named: source, in: documents))
        }
        completed = true
        return arrange(tracks, sources: copies.map(\.source), sheets: sheets)
    }

    /// The files to import, in natural order. A folder gives everything below it.
    private static func files(at source: URL) throws -> [URL] {
        let items: [URL]
        if try source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
            guard let files = FileManager.default.enumerator(
                at: source, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { throw CocoaError(.fileReadNoPermission) }
            items = files.compactMap { $0 as? URL }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        } else { items = [source] }
        return items.filter { item in
            let values = try? item.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            return values?.isRegularFile == true && values?.isSymbolicLink != true && (isMedia(item) || isCueSheet(item))
        }
    }

    private static func track(at file: URL, named source: URL, in documents: URL) async -> Track {
        let metadata = await MediaMetadata.read(file)
        var track = Track(
            title: metadata.title ?? source.deletingPathExtension().lastPathComponent, url: file,
            subtitle: metadata.tags.artist ?? "", kind: .file,
            id: "local:" + file.pathComponents.dropFirst(documents.pathComponents.count).joined(separator: "/"),
            duration: metadata.duration, artwork: metadata.cover.flatMap { CoverStore.save($0) }
        )
        track.tags = metadata.tags
        return track
    }

    /// Puts the tracks of a CUE sheet in place of the file they are in.
    private static func arrange(_ tracks: [Track], sources: [URL], sheets: [URL: CueSheet]) -> [Track] {
        var parts = [URL: [Track]]()
        for (location, sheet) in sheets {
            let folder = location.deletingLastPathComponent()
            let near = sources.indices.filter { sources[$0].deletingLastPathComponent() == folder }
            // Files chosen one by one can come from different places, so the name alone also counts.
            let candidates = near.isEmpty ? Array(sources.indices) : near
            for name in Set(sheet.entries.map(\.file)) {
                guard let match = CueSheet.match(name, in: candidates.map { sources[$0].lastPathComponent }),
                      let index = candidates.first(where: { sources[$0].lastPathComponent == match }) else { continue }
                parts[sources[index]] = sheet.tracks { $0 == name ? tracks[index] : nil }
            }
        }
        return zip(sources, tracks).flatMap { source, track in
            guard let found = parts[source], var only = found.first else { return [track] }
            guard found.count == 1 else { return found }
            // The only track in a file is the whole file, with a better title.
            only.id = track.id
            only.segment = nil
            only.duration = track.duration
            return [only]
        }
    }
}
