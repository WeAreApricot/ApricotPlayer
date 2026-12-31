/// Decides which row VoiceOver returns to after a pushed screen or a sheet.
/// Rows are named by their lasting ids, never by title or position.
struct RowFocus: Equatable {
    private var origin: String?
    private var neighbours: [String] = []

    /// Remembers the row whose action opened something.
    mutating func leave(from id: String, rows: [String]) {
        origin = id
        guard let index = rows.firstIndex(of: id) else {
            neighbours = []
            return
        }
        // The next surviving row comes first, then the previous one.
        neighbours = Array(rows[(index + 1)...].prefix(50)) + rows[..<index].suffix(50).reversed()
    }

    /// The row to focus, once per departure; `nil` when nothing is remembered
    /// or neither the row nor a neighbour is left.
    mutating func comeBack(rows: [String]) -> String? {
        guard let origin else { return nil }
        self.origin = nil
        let present = Set(rows)
        return present.contains(origin) ? origin : neighbours.first(where: present.contains)
    }
}
