struct StationPage: Sendable {
    var stations: [Station]
    /// How many stations the catalog sent, before the filters.
    var received: Int
    var hasMore: Bool
}
