import Foundation

/// The saved part of Radio.
struct RadioLibrary: Codable, Equatable {
    var favorites: [Station] = []
    var myStations: [Station] = []
    var recent: [Station] = []
    var globalFilters = RadioFilters.initialForAllLists
    var localFilters: [String: RadioFilters] = [:]
}
