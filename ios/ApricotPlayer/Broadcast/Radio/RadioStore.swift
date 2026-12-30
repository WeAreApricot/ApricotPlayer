import Foundation
import Observation

/// Favorites, own stations, recently played stations and filters of Radio.
@MainActor @Observable
final class RadioStore {
    static let shared = RadioStore()

    private(set) var library = RadioLibrary()
    /// A problem with the saved data, shown until it is read.
    var message: String?

    @ObservationIgnored let client: RadioClient
    @ObservationIgnored private let file: StoredFile<RadioLibrary>
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private var canSave = true
    @ObservationIgnored private var lastSurprise: String?
    @ObservationIgnored private var lastPlayed: String?

    init(directory: URL = .broadcastDirectory, secrets: any SecretStore = KeychainSecretStore(), client: RadioClient = RadioClient()) {
        file = StoredFile(url: directory.appending(path: "radio.json"))
        self.secrets = secrets
        self.client = client
        switch file.load() {
        case .missing: break
        case .value(let value): library = value
        case .damaged: message = String(localized: "Shranjeni podatki radia so bili poškodovani. Ohranjeni so v ločeni datoteki, radio pa začenja s praznim seznamom.")
        case .unavailable:
            canSave = false
            message = String(localized: "Shranjenih podatkov radia trenutno ni mogoče prebrati. Spremembe ne bodo shranjene.")
        }
    }

    func isFavorite(_ station: Station) -> Bool {
        library.favorites.contains { $0.id == station.id }
    }

    /// `true` when the station was added.
    @discardableResult
    func toggleFavorite(_ station: Station) throws -> Bool {
        let isAdding = !isFavorite(station)
        try change {
            if isAdding {
                $0.favorites.append(station)
            } else {
                $0.favorites.removeAll { $0.id == station.id }
            }
        }
        return isAdding
    }

    func clearRecent() throws {
        try change { $0.recent = [] }
    }

    /// Keeps a station that started to play and tells the catalog, once per start.
    func played(_ station: Station) {
        guard lastPlayed != station.id else { return }
        lastPlayed = station.id
        do {
            try change {
                $0.recent.removeAll { $0.id == station.id }
                $0.recent.insert(station, at: 0)
                $0.recent = Array($0.recent.prefix(200))
            }
        } catch {
            message = error.localizedDescription
        }
        guard !station.isCustom else { return }
        Task { [client] in try? await client.clicked(station.id) }
    }

    func stoppedPlaying() {
        lastPlayed = nil
    }

    func filters(for list: RadioList) -> RadioFilters {
        library.localFilters[list.filterKey] ?? RadioFilters()
    }

    func setFilters(global: RadioFilters, local: RadioFilters, for list: RadioList?) throws {
        try change {
            $0.globalFilters = global
            if let list { $0.localFilters[list.filterKey] = local == RadioFilters() ? nil : local }
        }
    }

    func surprise(_ category: RadioCategory) async throws -> Station? {
        let station = try await client.randomStation(category, global: library.globalFilters, avoiding: lastSurprise)
        if let station { lastSurprise = station.id }
        return station
    }

    // MARK: Own stations

    /// The stream of a station, from the Keychain when it is private.
    func address(of station: Station) -> URL? {
        guard station.hasPrivateAddress else { return station.streamURL }
        return privateAddresses(station.id)?.stream
    }

    func privateStream(id: String) -> URL? {
        privateAddresses(id)?.stream
    }

    /// The address as the user typed it, for editing.
    func typedAddress(of station: Station) -> String {
        station.hasPrivateAddress ? privateAddresses(station.id)?.typed ?? "" : station.url
    }

    /// Adds a station or changes the given one. A .pls or .m3u address is read
    /// now, so the station later plays without a delay.
    func saveStation(name: String, address: String, replacing old: Station?) async throws {
        let name = name.trimmed
        guard !name.isEmpty, !address.trimmed.isEmpty else { throw RadioError.incompleteStation }
        guard let typed = URL.web(address), typed.scheme?.lowercased() == "https" else { throw RadioError.badAddress }
        var stream = typed
        if StationPlaylist.isPlaylist(typed) {
            do {
                let data = try await client.http.fetch(BroadcastHTTP.request(typed, timeout: 10), 65_536)
                guard let first = StationPlaylist.firstStream(in: String(decoding: data, as: UTF8.self)) else { throw RadioError.unreadableStation }
                guard first.scheme?.lowercased() == "https" else { throw RadioError.badAddress }
                stream = first
            } catch is HTTPFailure {
                throw RadioError.unreadableStation
            }
        }
        var station = old ?? Station(stationuuid: Station.customPrefix + UUID().uuidString.lowercased())
        station.name = name
        station.hasPrivateAddress = typed.carriesLogin || stream.carriesLogin
        station.url = station.hasPrivateAddress ? "" : typed.absoluteString
        station.urlResolved = station.hasPrivateAddress ? "" : stream.absoluteString
        let key = Self.secretKey(station.id)
        let previous: Data?
        do {
            previous = try secrets.read(key)
            if station.hasPrivateAddress {
                try secrets.write(JSONEncoder().encode(PrivateStationAddress(typed: typed.absoluteString, stream: stream)), for: key)
            }
        } catch {
            throw RadioError.cannotSave
        }
        do {
            try change { library in
                if let index = library.myStations.firstIndex(where: { $0.id == station.id }) {
                    library.myStations[index] = station
                } else {
                    library.myStations.append(station)
                }
                // Favorites and history show the changed station too.
                for list in [\RadioLibrary.favorites, \.recent] {
                    if let index = library[keyPath: list].firstIndex(where: { $0.id == station.id }) { library[keyPath: list][index] = station }
                }
            }
        } catch {
            if let previous { try? secrets.write(previous, for: key) } else { try? secrets.remove(key) }
            throw error
        }
        if !station.hasPrivateAddress { try? secrets.remove(key) }
    }

    func deleteStation(_ station: Station) throws {
        try change {
            $0.myStations.removeAll { $0.id == station.id }
            $0.favorites.removeAll { $0.id == station.id }
            $0.recent.removeAll { $0.id == station.id }
        }
        try? secrets.remove(Self.secretKey(station.id))
    }

    private func privateAddresses(_ id: String) -> PrivateStationAddress? {
        guard let data = try? secrets.read(Self.secretKey(id)) else { return nil }
        return try? JSONDecoder().decode(PrivateStationAddress.self, from: data)
    }

    private static func secretKey(_ id: String) -> String { "station.\(id)" }

    /// The change stays only when it was saved.
    private func change(_ edit: (inout RadioLibrary) -> Void) throws {
        guard canSave else { throw RadioError.cannotSave }
        var next = library
        edit(&next)
        do {
            try file.save(next)
        } catch {
            throw RadioError.cannotSave
        }
        library = next
    }
}
