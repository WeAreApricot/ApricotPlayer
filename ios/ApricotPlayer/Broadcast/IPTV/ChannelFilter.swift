import Foundation

/// Which channels a screen shows.
struct ChannelFilter: Hashable, Sendable {
    var kind: ChannelKind?
    /// `nil` for every category; empty for channels without one.
    var group: String?
    var search = ""

    @concurrent
    func apply(to channels: [IPTVChannel]) async -> [IPTVChannel] {
        let text = search.trimmed
        var result: [IPTVChannel] = []
        for (index, channel) in channels.enumerated() {
            if index.isMultiple(of: 5000), Task.isCancelled { return [] }
            guard kind == nil || channel.kind == kind, group == nil || channel.group == group,
                text.isEmpty || channel.name.localizedStandardContains(text)
            else { continue }
            result.append(channel)
        }
        return result
    }
}
