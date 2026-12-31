/// Rebuilds a mixed list for a new order of its shared entries. Entries only
/// this device understands stay behind the entry they followed.
func weave<Row>(
    _ rows: [Row],
    into keys: [String],
    key: (Row) -> String?,
    make: (String) -> Row?
) -> [Row] {
    let rowKeys = rows.map(key)
    var remaining: [String: Int] = [:]
    for key in keys { remaining[key, default: 0] += 1 }

    var leading: [Row] = []
    var shared: [String: [(row: Row, followers: [Row])]] = [:]
    var anchor: (key: String, index: Int)?
    for (row, key) in zip(rows, rowKeys) {
        if let key {
            // Followers of a removed entry move to the one before it.
            guard let count = remaining[key], count > 0 else { continue }
            remaining[key] = count - 1
            shared[key, default: []].append((row, []))
            anchor = (key, shared[key, default: []].count - 1)
        } else if let anchor {
            shared[anchor.key]?[anchor.index].followers.append(row)
        } else {
            leading.append(row)
        }
    }

    var used: [String: Int] = [:]
    var result = leading
    for key in keys {
        let index = used[key, default: 0]
        used[key] = index + 1
        if let entries = shared[key], index < entries.count {
            result.append(entries[index].row)
            result += entries[index].followers
        } else if let row = make(key) {
            result.append(row)
        }
    }
    return result
}
