import Foundation

/// A value copy of the library, safe to compare and change off the main actor.
struct PhoneData: Codable, Equatable, Sendable {
    var tracks: [Track] = []
    var favorites: [Track] = []
    var later: [Track] = []
    var history: [Track] = []
    var playlists: [PhonePlaylist] = []
    var bookmarks: [PhoneBookmark] = []
    var positions: [String: Double] = [:]
    /// Off when the user does not want a history on this phone.
    var keepsHistory = true
    /// The podcasts on the phone, and whether each has a login. Those that had one count as having it.
    var feeds: [String: Bool] = [:]
    var memory = EpisodeMemory()

    /// Saved copies hold only the lists.
    private enum CodingKeys: String, CodingKey {
        case tracks, favorites, later, history, playlists, bookmarks, positions, keepsHistory
    }

    var everyTrack: [Track] {
        tracks + favorites + later + history + playlists.flatMap(\.tracks) + bookmarks.map(\.track)
    }

    /// Addresses of sources that never leave this device, whatever they look like.
    var privateAddresses: Set<String> {
        let privacy = privacy
        let listed = everyTrack.filter { Self.staysHere($0) || privacy.isPrivate($0) }.flatMap {
            [SyncAddress.canonical($0.url.absoluteString), SyncAddress.canonical($0.id)].compactMap(\.self)
        }
        return Set(listed).union(memory.addresses.filter { privacy.isPrivateEpisode($0.key) }.values)
    }

    private static func staysHere(_ track: Track) -> Bool {
        track.kind == .iptv || track.kind == .file || track.kind == .audioVault || track.url.isFileURL
    }

    static func address(of track: Track, hiding blocked: Set<String>) -> String? {
        guard !staysHere(track), let address = SyncAddress.portable(track.url.absoluteString),
              !blocked.contains(address) else { return nil }
        return address
    }

    func snapshot(hiding blocked: Set<String>) -> SyncSnapshot {
        var result = SyncSnapshot()
        for category in SyncCategory.allCases where category != .history || keepsHistory {
            result.records[category] = [:]
        }
        for (category, list) in [
            (SyncCategory.favorites, favorites), (.later, later), (.history, history),
        ] where result.records[category] != nil {
            for track in list {
                guard let address = Self.address(of: track, hiding: blocked) else {
                    result.skipped += 1
                    continue
                }
                result.remember(track, at: address)
                result.insert(.item, for: address, in: category)
            }
        }
        for playlist in playlists {
            // The desktop knows a playlist by its name.
            guard SyncAddress.isShareable(name: playlist.name),
                  result.records[.playlists]?[playlist.name] == nil else {
                result.skipped += 1
                continue
            }
            var addresses: [String] = []
            for track in playlist.tracks {
                guard let address = Self.address(of: track, hiding: blocked) else {
                    result.skipped += 1
                    result.mixedPlaylists.insert(playlist.name)
                    continue
                }
                result.remember(track, at: address)
                addresses.append(address)
            }
            result.insert(.playlist(addresses), for: playlist.name, in: .playlists)
        }
        for bookmark in bookmarks {
            guard SyncAddress.isShareable(name: bookmark.name),
                  let address = Self.address(of: bookmark.track, hiding: blocked) else {
                result.skipped += 1
                continue
            }
            result.remember(bookmark.track, at: address)
            let key = bookmark.id.uuidString
            result.bookmarkTitles[key] = "\(bookmark.name), \(bookmark.track.title)"
            result.insert(
                .bookmark(address: address, seconds: bookmark.seconds, name: bookmark.name),
                for: key, in: .bookmarks
            )
        }

        let known = Dictionary(everyTrack.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // A later subscription can give an old URL-only position a stable episode ID.
        // Prefer that ID even after an intentional jump backwards.
        let episodeAddresses = Set(known.values.compactMap { track -> String? in
            guard track.kind == .episode, positions[track.id] != nil,
                  let address = Self.address(of: track, hiding: blocked), track.id != address else { return nil }
            return address
        })
        // The same for episodes whose podcast is gone, unless another one has the address now.
        // A position under the address itself is newer: playing the episode removes it.
        let remembered = memory.addresses.filter {
            known[$0.key] == nil && positions[$0.key] != nil && positions[$0.value] == nil
                && !episodeAddresses.contains($0.value)
        }
        let rememberedAddresses = Set(remembered.values)
        for (id, seconds) in positions.sorted(by: { $0.key < $1.key }) {
            if episodeAddresses.contains(id) || rememberedAddresses.contains(id) { continue }
            if known[id] == nil, memory.addresses[id] != nil, remembered[id] == nil { continue }
            // Like the desktop, the first seconds are not a saved position.
            guard seconds.isFinite, seconds >= 5 else { continue }
            let address: String? = if let track = known[id] {
                Self.address(of: track, hiding: blocked)
            } else {
                (remembered[id] ?? SyncAddress.portable(id)).flatMap { blocked.contains($0) ? nil : $0 }
            }
            guard let address else {
                result.skipped += 1
                continue
            }
            if let track = known[id] { result.remember(track, at: address) }
            result.insert(.position(seconds), for: address, in: .positions)
        }
        return result
    }

    /// - Parameter source: tracks of the computer, for entries new to the phone.
    mutating func apply(_ changes: [SyncChange], source: [String: Track], hiding blocked: Set<String>) {
        var catalog = source
        for track in everyTrack.reversed() {
            if let address = Self.address(of: track, hiding: blocked) { catalog[address] = track }
        }
        func key(_ track: Track) -> String? { Self.address(of: track, hiding: blocked) }
        func update(_ list: inout [Track], _ change: SyncChange) {
            if change.new == nil {
                list.removeAll { key($0) == change.key }
            } else if let track = catalog[change.key], !list.contains(where: { key($0) == change.key }) {
                // Listen later shows the newest first here and last on the desktop.
                if change.category == .later { list.insert(track, at: 0) } else { list.append(track) }
            }
        }

        for change in changes where change.target == .phone {
            switch change.category {
            case .favorites: update(&favorites, change)
            case .later: update(&later, change)
            case .history: update(&history, change)
            case .positions: continue
            case .playlists:
                let index = playlists.firstIndex { $0.name == change.key }
                let addresses: [String] = if case .playlist(let list)? = change.new { list } else { [] }
                let tracks = weave(
                    index.map { playlists[$0].tracks } ?? [], into: addresses, key: key, make: { catalog[$0] }
                )
                if let index {
                    // Removing a playlist never removes what only the phone has in it.
                    if change.new == nil && tracks.isEmpty {
                        playlists.remove(at: index)
                    } else {
                        playlists[index].tracks = tracks
                    }
                } else if change.new != nil {
                    playlists.append(PhonePlaylist(id: UUID(), name: change.key, tracks: tracks))
                }
            case .bookmarks:
                guard let id = UUID(uuidString: change.key) else { continue }
                let index = bookmarks.firstIndex { $0.id == id }
                guard case .bookmark(let address, let seconds, let name)? = change.new else {
                    if let index { bookmarks.remove(at: index) }
                    continue
                }
                guard let track = catalog[address] else { continue }
                let bookmark = PhoneBookmark(id: id, track: track, seconds: seconds, name: name)
                if let index { bookmarks[index] = bookmark } else { bookmarks.append(bookmark) }
            }
        }

        let positionChanges = changes.filter { $0.target == .phone && $0.category == .positions }
        guard !positionChanges.isEmpty else { return }
        // The phone keeps positions by track ID, which can differ from the address.
        var ids: [String: Set<String>] = [:]
        for track in everyTrack {
            if let address = key(track) { ids[address, default: []].insert(track.id) }
        }
        for id in positions.keys {
            if let address = memory.addresses[id] ?? SyncAddress.portable(id) { ids[address, default: []].insert(id) }
        }
        for change in positionChanges {
            let seconds: Double? = if case .position(let value)? = change.new { value } else { nil }
            for id in ids[change.key] ?? [change.key] { positions[id] = seconds }
        }
    }
}
