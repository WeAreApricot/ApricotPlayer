import Foundation

/// Radio Browser. Reading tries a second server; a vote is never repeated.
struct RadioClient: Sendable {
    static let pageSize = 100
    private static let limit = 8 * 1024 * 1024
    private static let servers = ["de1", "de2", "nl1"].compactMap { URL(string: "https://\($0).api.radio-browser.info/") }

    var http = BroadcastHTTP.live

    func stations(
        _ category: RadioCategory, search: String = "", global: RadioFilters, local: RadioFilters = RadioFilters(), offset: Int = 0
    ) async throws -> StationPage {
        try await page(category, search: search, global: global, local: local, offset: offset, isRandom: false)
    }

    /// A random working station; the last one plays again only when nothing
    /// else matches.
    func randomStation(_ category: RadioCategory, global: RadioFilters, avoiding last: String?) async throws -> Station? {
        for _ in 0..<3 {
            let page = try await page(category, search: "", global: global, local: RadioFilters(), offset: 0, isRandom: true)
            if let station = page.stations.filter({ $0.id != last }).randomElement() ?? page.stations.randomElement() {
                return station
            }
            if page.received == 0 { break }
        }
        return nil
    }

    private func page(
        _ category: RadioCategory, search: String, global: RadioFilters, local: RadioFilters, offset: Int, isRandom: Bool
    ) async throws -> StationPage {
        var global = global
        if isRandom { global.onlyWorking = true }
        let filters = [category.filters, global, local]
        let count = isRandom ? 50 : Self.pageSize
        let order = isRandom ? "random" : category.order
        var query = RadioFilters.query(filters)
        query += [
            URLQueryItem(name: "limit", value: String(count)),
            URLQueryItem(name: "offset", value: String(offset)),
            URLQueryItem(name: "order", value: order),
            URLQueryItem(name: "reverse", value: String(order != "name" && order != "random")),
        ]
        // The catalog caches answers, also random ones; an unknown value makes each its own.
        if isRandom { query.append(URLQueryItem(name: "draw", value: String(UInt32.random(in: 0...UInt32.max)))) }
        if !search.trimmed.isEmpty { query.append(URLQueryItem(name: "name", value: search.trimmed)) }
        var regionCountry = ""
        if case .region(let country, _) = category, !country.isEmpty {
            regionCountry = country
            query += [URLQueryItem(name: "country", value: country), URLQueryItem(name: "countryExact", value: "true")]
        }
        let received: [Station] = try await read(["json", "stations", "search"], query)
        let stations = received.filter { station in
            !station.id.isEmpty && !station.name.isEmpty && station.streamURL != nil
                && (regionCountry.isEmpty || regionCountry.caseInsensitiveCompare(station.country) == .orderedSame)
                && filters.allSatisfy { $0.matches(station) }
        }
        return StationPage(stations: stations, received: received.count, hasMore: !isRandom && received.count >= count)
    }

    func directory(_ kind: RadioDirectory, search: String = "", offset: Int = 0) async throws -> [RadioDirectoryEntry] {
        // Thousands of tags and languages: the most used come first.
        let isByUse = kind == .languages || kind == .tags
        var query: [URLQueryItem] = []
        var path = ["json", kind.rawValue]
        if kind != .countries {
            query = [
                URLQueryItem(name: "limit", value: String(Self.pageSize)),
                URLQueryItem(name: "offset", value: String(offset)),
                URLQueryItem(name: "order", value: isByUse ? "stationcount" : "name"),
                URLQueryItem(name: "reverse", value: String(isByUse)),
            ]
            // The catalog reads the searched text only from the path.
            if !search.trimmed.isEmpty { path.append(search.trimmed) }
        }
        return try await read(path, query)
    }

    func vote(_ id: String) async throws {
        struct Answer: Decodable {
            var ok: Bool
            var message: String?
        }
        let answer: Answer = try await read(["json", "vote", try Self.checked(id)], [], isMutation: true)
        if !answer.ok { throw RadioError.voteRejected(answer.message ?? "") }
    }

    /// Tells the catalog that a station was played, as its rules ask.
    func clicked(_ id: String) async throws {
        _ = try await data(["json", "url", try Self.checked(id)], [], isMutation: true)
    }

    private static func checked(_ id: String) throws -> String {
        guard UUID(uuidString: id) != nil else { throw RadioError.invalidStation }
        return id
    }

    private func read<Value: Decodable>(_ path: [String], _ query: [URLQueryItem], isMutation: Bool = false) async throws -> Value {
        let data = try await data(path, query, isMutation: isMutation)
        guard let value = try? JSONDecoder().decode(Value.self, from: data) else { throw RadioError.invalidData }
        return value
    }

    private func data(_ path: [String], _ query: [URLQueryItem], isMutation: Bool) async throws -> Data {
        var last = RadioError.connection
        for server in Self.servers.prefix(isMutation ? 1 : 2) {
            guard let url = BroadcastHTTP.address(path.reduce(server) { $0.appending(component: $1) }, query: query) else { throw RadioError.invalidData }
            do {
                return try await http.fetch(BroadcastHTTP.request(url, timeout: 15), Self.limit, .fixed)
            } catch let failure as HTTPFailure {
                last = RadioError(failure)
                switch failure {
                case .connection, .status(500...): continue
                default: throw last
                }
            }
        }
        throw last
    }
}
