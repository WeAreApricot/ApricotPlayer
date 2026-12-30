struct StationRowItem: Identifiable, Equatable {
    let station: Station
    let track: Track
    var id: String { station.id }
}
