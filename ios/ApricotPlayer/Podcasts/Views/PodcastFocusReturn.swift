/// Remembers a row and its neighbours, so focus survives a refresh or deletion.
struct PodcastFocusReturn: Equatable {
    let origin: String
    let order: [String]

    /// The original row, otherwise the next surviving one, then the previous one.
    func target(in current: [String]) -> String? {
        let available = Set(current)
        if available.contains(origin) { return origin }
        guard let index = order.firstIndex(of: origin) else { return current.first }
        return order[(index + 1)...].first(where: available.contains)
            ?? order[..<index].last(where: available.contains)
            ?? current.first
    }
}
