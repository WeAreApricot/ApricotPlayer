/// The rows on the listening home. While VoiceOver is in a section, its rows keep their order and stay,
/// also when they no longer belong there. Only their titles follow the library.
struct HomeContent: Equatable {
    static let limit = 3

    private(set) var rows: [HomeSection: [Track]] = [:]
    private(set) var counts: [HomeSection: Int] = [:]

    var isEmpty: Bool { rows.values.allSatisfy(\.isEmpty) }

    mutating func update(to lists: HomeLists, holding held: HomeSection?) {
        for section in HomeSection.allCases {
            let wanted = lists.tracks[section] ?? []
            counts[section] = wanted.count
            if section == held, let shown = rows[section], !shown.isEmpty {
                rows[section] = shown.map { old in
                    HomeSection.allCases.lazy.compactMap { lists.tracks[$0]?.first { $0.id == old.id } }.first ?? old
                }
            } else {
                rows[section] = Array(wanted.prefix(Self.limit))
            }
        }
    }

    /// Everything fits when there are only a few, so the way to the whole list would lead to the same rows.
    func showsWhole(_ section: HomeSection) -> Bool {
        section.whole != nil && !(rows[section] ?? []).isEmpty && (counts[section] ?? 0) > Self.limit
    }
}
