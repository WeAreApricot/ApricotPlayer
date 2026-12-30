import Foundation

struct RadioFilters: Codable, Equatable, Sendable {
    var country = ""
    var region = ""
    var language = ""
    var tags = ""
    var codec = ""
    var minimumBitrate = 0
    var maximumBitrate = 0
    var onlyWorking = false
    var httpsOnly = false

    static let initialForAllLists = RadioFilters(onlyWorking: true)

    var isBitrateOrderValid: Bool { maximumBitrate == 0 || maximumBitrate >= minimumBitrate }

    func matches(_ station: Station) -> Bool {
        Self.same(country, station.countrycode)
            && Self.same(region, station.state)
            && Self.listed(language, in: station.language)
            && Self.parts(tags).allSatisfy { Self.listed($0, in: station.tags) }
            && Self.same(codec, station.codec)
            && station.bitrate >= minimumBitrate
            && (maximumBitrate == 0 || station.bitrate <= maximumBitrate)
            && (!onlyWorking || station.lastcheckok == 1)
            && (!httpsOnly || station.streamURL?.isSecure == true)
    }

    /// Both filters at once in the query. Where they ask for different values
    /// the first is sent and `matches` checks the other. Tags add up.
    static func query(_ filters: [RadioFilters]) -> [URLQueryItem] {
        func first(_ field: KeyPath<RadioFilters, String>) -> String {
            filters.lazy.map { $0[keyPath: field].trimmed }.first { !$0.isEmpty } ?? ""
        }
        var items = [
            ("countrycode", first(\.country)), ("state", first(\.region)), ("language", first(\.language)),
            ("tagList", filters.flatMap { parts($0.tags) }.joined(separator: ",")), ("codec", first(\.codec)),
        ].filter { !$0.1.isEmpty }.map { URLQueryItem(name: $0.0, value: $0.1) }
        let minimum = filters.map(\.minimumBitrate).max() ?? 0
        if minimum > 0 { items.append(URLQueryItem(name: "bitrateMin", value: String(minimum))) }
        if let maximum = filters.map(\.maximumBitrate).filter({ $0 > 0 }).min() {
            items.append(URLQueryItem(name: "bitrateMax", value: String(maximum)))
        }
        if filters.contains(where: \.onlyWorking) { items.append(URLQueryItem(name: "hidebroken", value: "true")) }
        if filters.contains(where: \.httpsOnly) { items.append(URLQueryItem(name: "is_https", value: "true")) }
        return items
    }

    private static func parts(_ text: String) -> [String] {
        text.split(separator: ",").map { String($0).trimmed }.filter { !$0.isEmpty }
    }

    private static func same(_ wanted: String, _ actual: String) -> Bool {
        wanted.trimmed.isEmpty || wanted.trimmed.caseInsensitiveCompare(actual.trimmed) == .orderedSame
    }

    private static func listed(_ wanted: String, in actual: String) -> Bool {
        wanted.trimmed.isEmpty || parts(actual).contains { same(wanted, $0) }
    }
}

extension RadioFilters {
    /// Filters saved by an older version lack newer fields.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            country: try values.decodeIfPresent(String.self, forKey: .country) ?? "",
            region: try values.decodeIfPresent(String.self, forKey: .region) ?? "",
            language: try values.decodeIfPresent(String.self, forKey: .language) ?? "",
            tags: try values.decodeIfPresent(String.self, forKey: .tags) ?? "",
            codec: try values.decodeIfPresent(String.self, forKey: .codec) ?? "",
            minimumBitrate: try values.decodeIfPresent(Int.self, forKey: .minimumBitrate) ?? 0,
            maximumBitrate: try values.decodeIfPresent(Int.self, forKey: .maximumBitrate) ?? 0,
            onlyWorking: try values.decodeIfPresent(Bool.self, forKey: .onlyWorking) ?? false,
            httpsOnly: try values.decodeIfPresent(Bool.self, forKey: .httpsOnly) ?? false
        )
    }
}
