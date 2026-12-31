/// One row of the first Radio screen.
struct RadioHubRow: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let destination: RadioDestination

    static func list(_ list: RadioList, _ symbol: String) -> RadioHubRow {
        RadioHubRow(id: list.filterKey, title: list.title, symbol: symbol, destination: .stations(list))
    }

    static func directory(_ directory: RadioDirectory, _ symbol: String) -> RadioHubRow {
        RadioHubRow(id: directory.rawValue, title: directory.title, symbol: symbol, destination: .directory(directory, isSurprise: false))
    }
}
