import Foundation

/// One section of subscriptions. Feeds without a category come last.
struct PodcastFeedGroup: Identifiable, Equatable {
    let category: String
    let title: String
    let feeds: [PodcastFeed]

    var id: String { category }

    static func groups(_ feeds: [PodcastFeed], category selected: String = "") -> [PodcastFeedGroup] {
        let visible = selected.isEmpty ? feeds : feeds.filter { $0.category == selected }
        let grouped = Dictionary(grouping: visible, by: \.category)
        let names = grouped.keys.filter { !$0.isEmpty }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        var groups = names.map { PodcastFeedGroup(category: $0, title: $0, feeds: grouped[$0] ?? []) }
        if let rest = grouped[""] {
            let title = names.isEmpty ? String(localized: "Naročnine") : String(localized: "Brez kategorije")
            groups.append(PodcastFeedGroup(category: "", title: title, feeds: rest))
        }
        return groups
    }
}
