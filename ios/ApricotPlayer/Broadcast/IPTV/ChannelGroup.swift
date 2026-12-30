import Foundation

/// A row that opens a kind or a category.
struct ChannelGroup: Hashable, Identifiable, Sendable {
    var filter: ChannelFilter
    var title: String
    var count: Int
    var id: String { rowID }
    /// The same after a refresh, also when the number of channels changes.
    var rowID: String { "\(filter.kind?.rawValue ?? "")|\(filter.group.map { "=" + $0 } ?? "*")" }

    @concurrent
    static func kinds(in channels: [IPTVChannel]) async -> [ChannelGroup] {
        var counts: [ChannelKind: Int] = [:]
        for channel in channels { counts[channel.kind, default: 0] += 1 }
        return ChannelKind.allCases.compactMap { kind in
            counts[kind].map { ChannelGroup(filter: ChannelFilter(kind: kind), title: kind.title, count: $0) }
        }
    }

    /// Categories in the provider's order. Empty when there is nothing to choose.
    @concurrent
    static func categories(of kind: ChannelKind, in channels: [IPTVChannel]) async -> [ChannelGroup] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for channel in channels where channel.kind == kind {
            if counts[channel.group] == nil { order.append(channel.group) }
            counts[channel.group, default: 0] += 1
        }
        guard order.count > 1 else { return [] }
        let all = ChannelGroup(filter: ChannelFilter(kind: kind), title: String(localized: "Vse kategorije"), count: counts.values.reduce(0, +))
        return [all] + order.map { group in
            let title = group.isEmpty ? String(localized: "Brez kategorije") : group
            return ChannelGroup(filter: ChannelFilter(kind: kind, group: group), title: title, count: counts[group] ?? 0)
        }
    }
}
