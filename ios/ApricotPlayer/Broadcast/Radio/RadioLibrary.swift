import Foundation

/// The saved part of Radio.
struct RadioLibrary: Codable, Equatable {
    var favorites: [Station] = []
    var myStations: [Station] = []
    var recent: [Station] = []
    var globalFilters = RadioFilters.initialForAllLists
    var localFilters: [String: RadioFilters] = [:]
    /// Says each new song of the playing station.
    var announcesSongs = false
}

extension RadioLibrary {
    /// Data saved by an older version lacks newer fields.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            favorites: try values.decodeIfPresent([Station].self, forKey: .favorites) ?? [],
            myStations: try values.decodeIfPresent([Station].self, forKey: .myStations) ?? [],
            recent: try values.decodeIfPresent([Station].self, forKey: .recent) ?? [],
            globalFilters: try values.decodeIfPresent(RadioFilters.self, forKey: .globalFilters) ?? .initialForAllLists,
            localFilters: try values.decodeIfPresent([String: RadioFilters].self, forKey: .localFilters) ?? [:],
            announcesSongs: try values.decodeIfPresent(Bool.self, forKey: .announcesSongs) ?? false
        )
    }
}
