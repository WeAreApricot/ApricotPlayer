import Foundation

/// The desktop orders history by play time and keeps one row for each item,
/// the phone keeps only the order. This carries a repeated play across.
enum HistoryTimes {
    /// - Parameter played: by track ID.
    static func byAddress(_ history: [Track], played: [String: Date], hiding blocked: Set<String>) -> [String: Date] {
        history.reduce(into: [:]) { result, track in
            guard let address = PhoneData.address(of: track, hiding: blocked), let date = played[track.id] else { return }
            result[address] = max(result[address] ?? date, date)
        }
    }

    /// Moves items that were played again on the phone to their new time.
    /// - Returns: nil when nothing changed.
    static func refresh(_ history: JSONValue?, played: [String: Date], hiding blocked: Set<String>) -> JSONValue? {
        guard let rows = history?.items else { return nil }
        var isChanged = false
        let updated = rows.map { row in
            guard let address = DesktopRow.address(row, hiding: blocked),
                  let time = played[address]?.timeIntervalSince1970,
                  time > (row["timestamp"]?.seconds ?? 0) + 1 else { return row }
            isChanged = true
            return row.setting("timestamp", to: .number(time))
        }
        guard isChanged else { return nil }
        return .array(sorted(updated) { $0["timestamp"]?.seconds })
    }

    /// Newest first, by the later of both devices' plays.
    static func ordered(
        _ history: [Track], by document: JSONValue?, played: [String: Date], hiding blocked: Set<String>
    ) -> [Track] {
        let times = (document?.items ?? []).reduce(into: [String: Double]()) { times, row in
            guard let address = DesktopRow.address(row, hiding: blocked), let time = row["timestamp"]?.seconds else { return }
            times[address] = max(times[address] ?? 0, time)
        }
        return sorted(history) { track in
            let known = PhoneData.address(of: track, hiding: blocked).flatMap { times[$0] }
            return [known, played[track.id]?.timeIntervalSince1970].compactMap(\.self).max()
        }
    }

    /// An entry without a time stays behind the one it followed.
    static func sorted<Row>(_ rows: [Row], time: (Row) -> Double?) -> [Row] {
        var last = Double.infinity
        let dated = rows.enumerated().map { offset, row in
            last = time(row) ?? last
            return (row: row, time: last, offset: offset)
        }
        return dated.sorted { $0.time == $1.time ? $0.offset < $1.offset : $0.time > $1.time }.map(\.row)
    }
}
