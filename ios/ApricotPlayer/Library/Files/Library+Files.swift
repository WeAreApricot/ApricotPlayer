import Foundation

/// Imported files: every list keeps its own copy of a track, so a change goes through all of them.
extension Library {
    /// True for a file inside the app. A file in a chosen folder belongs to its provider.
    static func isImported(_ track: Track) -> Bool {
        guard track.kind == .file, track.url.isFileURL else { return false }
        let root = URL.documentsDirectory.resolvingSymlinksInPath().pathComponents
        return remap(track.url).resolvingSymlinksInPath().pathComponents.starts(with: root)
    }

    func updateFile(_ id: Track.ID, _ edit: (inout Track) -> Void) {
        func update(_ list: inout [Track]) {
            for index in list.indices where list[index].id == id && list[index].kind == .file { edit(&list[index]) }
        }
        update(&tracks)
        update(&favorites)
        update(&later)
        update(&history)
        if last?.id == id, last?.kind == .file, var track = last {
            edit(&track)
            last = track
        }
        for index in playlists.indices { update(&playlists[index].tracks) }
        for index in bookmarks.indices where bookmarks[index].track.id == id && bookmarks[index].track.kind == .file {
            edit(&bookmarks[index].track)
        }
    }

    /// The folder is only a label, so positions, bookmarks and playlists do not notice the move.
    func moveFiles(_ ids: Set<Track.ID>, to folder: String?) {
        for index in tracks.indices where ids.contains(tracks[index].id) { tracks[index].folder = folder }
        flush()
    }

    var fileFolders: [String] {
        Set(tracks.compactMap(\.folder)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Deletes the files with everything that belongs to them. Returns the tracks whose file could not be deleted.
    /// The file goes first, so a failure never loses a position of a recording that is still there.
    func deleteFiles(_ items: [Track], transcripts: TranscriptStore = TranscriptStore()) -> [Track] {
        let chosen = Set(items.map(\.id))
        var failed: [Track] = []
        var removed = Set<Track.ID>()
        for (_, parts) in Dictionary(grouping: items.filter(Self.isImported), by: { Self.remap($0.url) }) {
            let url = Self.remap(parts[0].url)
            // Tracks of a CUE sheet share one file. It stays while any of them stays.
            let isShared = tracks.contains { !chosen.contains($0.id) && $0.url.isFileURL && Self.remap($0.url) == url }
            if !isShared {
                do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {
                    // Already deleted in the Files app.
                } catch {
                    failed += parts
                    continue
                }
            }
            if !isShared, url.deletingLastPathComponent().lastPathComponent == "Media" {
                // Lyrics copied beside the file at import. Other text files in Documents belong to the listener.
                for type in ["lrc", "txt"] {
                    try? FileManager.default.removeItem(at: url.deletingPathExtension().appendingPathExtension(type))
                }
            }
            removed.formUnion(parts.map(\.id))
        }
        forget(removed)
        for id in removed {
            try? transcripts.remove(trackID: id)
            try? LyricsStore().remove(trackID: id)
        }
        return failed
    }

    private func forget(_ ids: Set<Track.ID>) {
        guard !ids.isEmpty else { return }
        let covers = Set(tracks.filter { ids.contains($0.id) }.compactMap(\.artwork))
        tracks.removeAll { ids.contains($0.id) }
        favorites.removeAll { ids.contains($0.id) }
        later.removeAll { ids.contains($0.id) }
        history.removeAll { ids.contains($0.id) }
        bookmarks.removeAll { ids.contains($0.track.id) }
        for index in playlists.indices { playlists[index].tracks.removeAll { ids.contains($0.id) } }
        if let last, ids.contains(last.id) { self.last = nil }
        for id in ids { positions[id] = nil }
        let used = Set(allTracks.compactMap(\.artwork).map(\.lastPathComponent))
        for cover in covers where !used.contains(cover.lastPathComponent) { CoverStore.remove(cover) }
        flush()
    }

    /// Files imported by an earlier version have no tags yet. Titles stay as the listener knows them.
    func readMissingTags() async {
        let missing = tracks.filter { $0.tags == nil && $0.segment == nil && Self.isImported($0) }
        guard !missing.isEmpty else { return }
        var found: [Track.ID: (metadata: MediaMetadata, cover: URL?)] = [:]
        for track in missing {
            let metadata = await MediaMetadata.read(Self.remap(track.url))
            guard !Task.isCancelled else { return }
            found[track.id] = (metadata, metadata.cover.flatMap { CoverStore.save($0) })
        }
        // One change at the end, so the list is not rebuilt for every file.
        var updated = tracks
        for index in updated.indices {
            guard let (metadata, cover) = found[updated[index].id], updated[index].tags == nil else { continue }
            updated[index].tags = metadata.tags
            if updated[index].duration == nil { updated[index].duration = metadata.duration }
            if updated[index].artwork == nil { updated[index].artwork = cover }
            if updated[index].subtitle.isEmpty { updated[index].subtitle = metadata.tags.artist ?? "" }
        }
        tracks = updated
    }
}
