import Foundation

/// The desktop files this app understands, with all other content untouched.
struct DesktopData: Sendable {
    static let sizeLimit = 64 * 1024 * 1024

    private(set) var documents: [SyncCategory: JSONValue] = [:]

    init() {}

    init(files: [SyncCategory: Data]) throws {
        for (category, data) in files {
            guard data.count <= Self.sizeLimit else { throw SyncError.tooLarge(category.fileName) }
            guard let document = try? JSONText.parse(data) else {
                throw SyncError.damaged(category.fileName)
            }
            try insert(document, for: category)
        }
    }

    mutating func insert(_ document: JSONValue, for category: SyncCategory) throws {
        let isValid = category == .positions ? document.fields != nil : document.items != nil
        guard isValid else { throw SyncError.damaged(category.fileName) }
        documents[category] = document
    }

    private static func media(of bookmark: JSONValue) -> JSONValue {
        guard let media = bookmark["media"], media.fields != nil else { return bookmark }
        return media
    }

    private var everyMedia: [JSONValue] {
        documents.flatMap { category, document -> [JSONValue] in
            let rows = document.items ?? []
            return switch category {
            case .positions: []
            case .playlists: rows.flatMap { $0["items"]?.items ?? [] }
            case .bookmarks: rows.flatMap { [$0, Self.media(of: $0)] }
            default: rows
            }
        }
    }

    var privateAddresses: Set<String> {
        Set(everyMedia.filter { DesktopRow.staysThere($0) }.compactMap {
            DesktopRow.rawAddress($0).flatMap(SyncAddress.canonical)
        })
    }

    private static func bookmarkAddress(_ row: JSONValue, hiding blocked: Set<String>) -> String? {
        DesktopRow.staysThere(row) ? nil : DesktopRow.address(media(of: row), hiding: blocked)
    }

    private static func position(_ key: String, hiding blocked: Set<String>) -> String? {
        SyncAddress.portable(key).flatMap { blocked.contains($0) ? nil : $0 }
    }

    func snapshot(hiding blocked: Set<String>) -> SyncSnapshot {
        var result = SyncSnapshot()
        func remember(_ row: JSONValue, _ address: String) {
            if let track = DesktopRow.track(row, at: address) { result.remember(track, at: address) }
        }
        for category in SyncCategory.allCases {
            guard let document = documents[category] else { continue }
            result.records[category] = [:]
            for (key, value) in (document.fields ?? [:]).sorted(by: { $0.key < $1.key })
            where category == .positions {
                guard let address = Self.position(key, hiding: blocked), let seconds = value.seconds else {
                    result.skipped += 1
                    continue
                }
                result.insert(.position(seconds), for: address, in: category)
            }
            for row in document.items ?? [] {
                switch category {
                case .positions:
                    break
                case .playlists:
                    guard let title = row["title"]?.text, SyncAddress.isShareable(name: title),
                          result.records[category]?[title] == nil else {
                        result.skipped += 1
                        continue
                    }
                    var addresses: [String] = []
                    for item in row["items"]?.items ?? [] {
                        guard let address = DesktopRow.address(item, hiding: blocked) else {
                            result.skipped += 1
                            result.mixedPlaylists.insert(title)
                            continue
                        }
                        remember(item, address)
                        addresses.append(address)
                    }
                    result.insert(.playlist(addresses), for: title, in: category)
                case .bookmarks:
                    let name = row["name"]?.text ?? ""
                    guard SyncAddress.isShareable(name: name),
                          let address = Self.bookmarkAddress(row, hiding: blocked) else {
                        result.skipped += 1
                        continue
                    }
                    let media = Self.media(of: row)
                    remember(media, address)
                    let key = DesktopRow.bookmarkKey(row, address: address)
                    let title = media["title"]?.text ?? row["media_title"]?.text ?? ""
                    result.bookmarkTitles[key] = "\(name), \(title)"
                    result.insert(
                        .bookmark(address: address, seconds: row["position"]?.seconds ?? 0, name: name),
                        for: key, in: category
                    )
                case .favorites, .later, .history:
                    guard let address = DesktopRow.address(row, hiding: blocked) else {
                        result.skipped += 1
                        continue
                    }
                    remember(row, address)
                    result.insert(.item, for: address, in: category)
                }
            }
        }
        return result
    }

    /// - Parameter source: tracks of the phone, for rows new to the computer.
    /// - Parameter played: when the phone last played an address.
    /// - Parameter history: the phone's history, newest first.
    /// - Returns: the categories whose files have to be written.
    mutating func apply(
        _ changes: [SyncChange], source: [String: Track], hiding blocked: Set<String>, now: Date,
        played: [String: Date] = [:], history: [String] = []
    ) -> Set<SyncCategory> {
        let changes = Dictionary(grouping: changes.filter { $0.target == .computer }, by: \.category)
        // Rows already on the computer know more about the item than the phone does.
        var catalog: [String: JSONValue] = source.reduce(into: [:]) { result, entry in
            result[entry.key] = DesktopRow.make(entry.value, at: entry.key)
        }
        for row in everyMedia {
            guard let address = DesktopRow.address(row, hiding: blocked), let fields = row.fields else { continue }
            let known = fields.filter { DesktopData.mediaFields.contains($0.key) }
            catalog[address] = .object(known)
        }
        let time = now.timeIntervalSince1970

        for (category, list) in changes {
            if category == .positions {
                var fields = documents[category]?.fields ?? [:]
                for change in list {
                    let existing = fields.keys.filter { Self.position($0, hiding: blocked) == change.key }
                    if case .position(let seconds)? = change.new {
                        for key in existing.isEmpty ? [change.key] : existing {
                            fields[key] = .number((seconds * 10).rounded() / 10)
                        }
                    } else {
                        existing.forEach { fields[$0] = nil }
                    }
                }
                documents[category] = .object(fields)
                continue
            }
            var rows = documents[category]?.items ?? []
            var added: [JSONValue] = []
            let playedAt = category == .history
                ? Self.playTimes(of: history, rows: rows, played: played, hiding: blocked)
                : [:]
            for change in list {
                switch category {
                case .positions:
                    break
                case .playlists:
                    Self.updatePlaylist(change, in: &rows, catalog: catalog, hiding: blocked, time: time)
                case .bookmarks:
                    Self.updateBookmark(change, in: &rows, catalog: catalog, hiding: blocked, time: time)
                case .favorites, .later, .history:
                    if change.new == nil {
                        rows.removeAll { DesktopRow.address($0, hiding: blocked) == change.key }
                    } else if var row = catalog[change.key] {
                        if category == .later {
                            row = row.setting("apricot_saved_ms", to: .integer(Int64(time * 1000) - Int64(added.count)))
                        } else if category == .history {
                            row = row.setting("action", to: .string("played"))
                                .setting("timestamp", to: .number(playedAt[change.key] ?? 0.001))
                        }
                        added.append(row)
                    }
                }
            }
            // The desktop shows the newest last in Listen later, first elsewhere.
            rows = category == .later ? rows + added.reversed() : added + rows
            if category == .history, !added.isEmpty { rows = HistoryTimes.sorted(rows) { $0["timestamp"]?.seconds } }
            documents[category] = .array(rows)
        }
        return Set(changes.keys)
    }

    /// When each entry was played. One without a known time goes just above the next older one that has it,
    /// or to the start of time: it must never count as newer than a real play on another device.
    private static func playTimes(
        of history: [String], rows: [JSONValue], played: [String: Date], hiding blocked: Set<String>
    ) -> [String: Double] {
        let written = rows.reduce(into: [String: Double]()) { result, row in
            guard let address = DesktopRow.address(row, hiding: blocked), let time = row["timestamp"]?.seconds else { return }
            result[address] = max(result[address] ?? 0, time)
        }
        var older = 0.0
        return history.reversed().reduce(into: [:]) { result, address in
            // Not zero: the desktop reads that as no time at all and asks which row to keep.
            older = played[address]?.timeIntervalSince1970 ?? written[address] ?? older + 0.001
            result[address] = older
        }
    }

    private static let mediaFields: Set<String> = [
        "kind", "title", "channel", "duration", "duration_seconds", "url", "webpage_url",
        "episode_id", "channel_id", "radio_station_id",
    ]

    private static func updatePlaylist(
        _ change: SyncChange, in rows: inout [JSONValue], catalog: [String: JSONValue],
        hiding blocked: Set<String>, time: Double
    ) {
        let index = rows.firstIndex { $0["title"]?.text == change.key }
        let addresses: [String] = if case .playlist(let list)? = change.new { list } else { [] }
        let items = weave(
            index.flatMap { rows[$0]["items"]?.items } ?? [], into: addresses,
            key: { DesktopRow.address($0, hiding: blocked) }, make: { catalog[$0] }
        )
        if let index {
            // Entries the phone cannot see keep the playlist alive.
            if change.new == nil && items.isEmpty {
                rows.remove(at: index)
            } else {
                rows[index] = rows[index].setting("items", to: .array(items)).setting("updated_at", to: .number(time))
            }
        } else if change.new != nil {
            rows.append(.object([
                "title": .string(change.key), "items": .array(items),
                "created_at": .number(time), "updated_at": .number(time),
            ]))
        }
    }

    private static func updateBookmark(
        _ change: SyncChange, in rows: inout [JSONValue], catalog: [String: JSONValue],
        hiding blocked: Set<String>, time: Double
    ) {
        let index = rows.firstIndex { row in
            guard let address = bookmarkAddress(row, hiding: blocked) else { return false }
            return DesktopRow.bookmarkKey(row, address: address) == change.key
        }
        guard case .bookmark(let address, let seconds, let name)? = change.new else {
            if let index { rows.remove(at: index) }
            return
        }
        guard let media = catalog[address] else { return }
        var row = index.map { rows[$0] } ?? .object([
            "id": .string(change.key.lowercased()), "created_at": .number(time),
        ])
        if index == nil || bookmarkAddress(row, hiding: blocked) != address {
            row = row.setting("media", to: media).setting("media_key", to: .string(address))
                .setting("media_title", to: media["title"])
        }
        row = row.setting("name", to: .string(name)).setting("position", to: .number(seconds))
            .setting("updated_at", to: .number(time))
        // The desktop refuses an excerpt that ends before it starts.
        if let end = row["end_position"]?.seconds, end <= seconds {
            row = row.setting("end_position", to: nil)
        }
        if let index { rows[index] = row } else { rows.append(row) }
    }

    func encoded(_ category: SyncCategory) -> Data {
        JSONText.data(documents[category] ?? .null)
    }
}
