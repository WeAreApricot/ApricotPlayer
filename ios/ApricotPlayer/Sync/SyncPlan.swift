import Foundation

/// A three-way comparison with the last state both sides shared.
struct SyncPlan: Identifiable, Sendable {
    let id = UUID()
    let phone: SyncSnapshot
    let computer: SyncSnapshot
    let base: SyncRecords
    let conflicts: [SyncConflict]
    let writesComputer: Bool
    private let automatic: [SyncChange]
    private let settled: SyncRecords

    /// Without a base nothing counts as deleted, both sides are only added to.
    /// - Parameter writesComputer: false for a one-time import into the phone.
    init(phone: SyncSnapshot, computer: SyncSnapshot, base: SyncRecords?, writesComputer: Bool = true) {
        var changes: [SyncChange] = []
        var conflicts: [SyncConflict] = []
        var settled: SyncRecords = [:]
        var known = base ?? [:]

        for category in SyncCategory.allCases {
            // A missing file is not a list of deletions.
            if computer.records[category] == nil { known[category] = nil }
            // A category the user turned off on the phone is not touched.
            guard phone.records[category] != nil else {
                settled[category] = known[category]
                continue
            }
            if !writesComputer && computer.records[category] == nil { continue }
            let here = phone.records[category] ?? [:]
            let there = computer.records[category] ?? [:]
            let before = known[category] ?? [:]
            var seen = Set<String>()
            let keys = ((phone.order[category] ?? []) + (computer.order[category] ?? []) + before.keys.sorted())
                .filter { seen.insert($0).inserted }

            for key in keys {
                let mine = here[key], theirs = there[key], old = before[key]
                if SyncValue.same(mine, theirs) {
                    settled[category, default: [:]][key] = mine
                    continue
                }
                if Self.leavesApart(category, key: key, phone: phone, computer: computer, old: old) {
                    settled[category, default: [:]][key] = old
                    continue
                }
                let title = Self.title(category, key: key, phone: phone, computer: computer)
                func change(_ target: SyncChange.Target, from: SyncValue?, to: SyncValue?) {
                    changes.append(SyncChange(
                        target: target, category: category, key: key, title: title, old: from, new: to
                    ))
                    settled[category, default: [:]][key] = to
                }
                if SyncValue.same(mine, old) {
                    change(.phone, from: mine, to: theirs)
                } else if SyncValue.same(theirs, old) {
                    if writesComputer { change(.computer, from: theirs, to: mine) }
                } else {
                    conflicts.append(SyncConflict(
                        id: SyncKey(category: category, key: key), title: title, phone: mine, computer: theirs
                    ))
                }
            }
        }
        self.phone = phone
        self.computer = computer
        self.base = known
        self.conflicts = conflicts
        self.writesComputer = writesComputer
        automatic = changes
        self.settled = settled
    }

    var deletions: [SyncChange] { automatic.filter { $0.new == nil } }

    func changes(choices: [SyncKey: SyncConflict.Choice], deleting: Bool) -> [SyncChange] {
        var result = automatic.filter { deleting || $0.new != nil }
        for conflict in conflicts {
            let choice = conflict.decision(in: choices)
            guard choice != .later else { continue }
            let value = conflict.value(for: choice)
            for (target, old) in [(SyncChange.Target.phone, conflict.phone), (.computer, conflict.computer)]
            where !SyncValue.same(old, value) && (target == .phone || writesComputer) {
                result.append(SyncChange(
                    target: target, category: conflict.id.category, key: conflict.id.key,
                    title: conflict.title, old: old, new: value
                ))
            }
        }
        return result
    }

    /// The new shared state. Undecided and held records keep the old one, so
    /// the next comparison finds them again.
    func nextBase(
        choices: [SyncKey: SyncConflict.Choice], deleting: Bool, holding held: Set<SyncKey>
    ) -> SyncRecords {
        var next = settled
        func keepOld(_ key: SyncKey) {
            next[key.category, default: [:]][key.key] = base[key.category]?[key.key]
        }
        for conflict in conflicts {
            let choice = conflict.decision(in: choices)
            if choice == .later {
                keepOld(conflict.id)
            } else {
                next[conflict.id.category, default: [:]][conflict.id.key] = conflict.value(for: choice)
            }
        }
        if !deleting { deletions.forEach { keepOld($0.record) } }
        held.forEach(keepOld)
        return next
    }

    /// Records that changed on the phone after the preview, such as the
    /// position of what is playing. They wait for the next sync.
    func drift(in current: SyncSnapshot) -> Set<SyncKey> {
        var result = Set<SyncKey>()
        for category in SyncCategory.allCases {
            let then = phone.records[category] ?? [:], now = current.records[category] ?? [:]
            for key in Set(then.keys).union(now.keys) where !SyncValue.same(then[key], now[key]) {
                result.insert(SyncKey(category: category, key: key))
            }
        }
        return result
    }

    private static func leavesApart(
        _ category: SyncCategory, key: String, phone: SyncSnapshot, computer: SyncSnapshot, old: SyncValue?
    ) -> Bool {
        let mine = phone.records[category]?[key], theirs = computer.records[category]?[key]
        switch category {
        case .history:
            // Each side trims its own history. That must not empty the other.
            return old != nil && (mine == nil || theirs == nil)
        case .playlists:
            // A playlist with nothing the other side can use.
            let lonely = mine == nil ? (theirs, computer) : (theirs == nil ? (mine, phone) : (nil, phone))
            return old == nil && lonely.0 == .playlist([]) && lonely.1.mixedPlaylists.contains(key)
        default:
            return false
        }
    }

    private static func title(
        _ category: SyncCategory, key: String, phone: SyncSnapshot, computer: SyncSnapshot
    ) -> String {
        switch category {
        case .playlists:
            key
        case .bookmarks:
            phone.bookmarkTitles[key] ?? computer.bookmarkTitles[key] ?? String(localized: "Zaznamek")
        default:
            phone.tracks[key]?.title ?? computer.tracks[key]?.title ?? URL(string: key)?.lastPathComponent ?? key
        }
    }
}
