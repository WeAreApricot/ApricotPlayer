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

    /// The stream of a station whose address is in the Keychain.
    func privateStream(id: String) throws -> StreamRequest {
        guard let saved = privateAddresses(id) else { throw RadioError.unreadableStation }
        let rule = TransportRule.login(allowsHTTP: saved.allowsHTTP == true)
        guard rule.permits(saved.stream) else { throw StreamError.insecure }
        return StreamRequest(url: saved.stream, rule: rule)
    }

    func setAnnouncesSongs(_ isOn: Bool) throws {
        try change { $0.announcesSongs = isOn }
    }

    /// The address as the user typed it, for editing.
    func typedAddress(of station: Station) -> String {
        station.hasPrivateAddress ? privateAddresses(station.id)?.typed ?? "" : station.url
    }

    /// Adds a station or changes the given one. A .pls or .m3u address is read
    /// now, so the station later plays without a delay. An address with a login
    /// over HTTP throws `StreamError.insecure` until the listener confirms it.
    func saveStation(name: String, address: String, replacing old: Station?, allowsHTTP: Bool = false) async throws {
        let name = name.trimmed
        guard !name.isEmpty, !address.trimmed.isEmpty else { throw RadioError.incompleteStation }
        guard let typed = URL.web(address) else { throw RadioError.badAddress }
        let known = old.flatMap { privateAddresses($0.id) }
        let isKnownServer = known?.allowsHTTP == true && known.flatMap { URL.web($0.typed) }?.authority == typed.authority
        let login = TransportRule.login(allowsHTTP: allowsHTTP || isKnownServer)
        guard !typed.carriesLogin || login.permits(typed) else { throw StreamError.insecure }
        var stream = typed
        if StationPlaylist.isPlaylist(typed) {
            do {
                let fetch = client.http.fetch
                let data = typed.carriesLogin
                    ? try await fetch(BroadcastHTTP.request(typed, timeout: 10), 65_536, login)
                    : try await TransportMemory.shared.secureFirst(typed) { try await fetch(BroadcastHTTP.request($0, timeout: 10), 65_536, .open) }
                guard let first = StationPlaylist.firstStream(in: String(decoding: data, as: UTF8.self)) else { throw RadioError.unreadableStation }
                guard !(typed.carriesLogin || first.carriesLogin) || login.permits(first) else { throw StreamError.insecure }
                stream = first
            } catch HTTPFailure.insecureRedirect {
                throw StreamError.insecureRedirect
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
                try secrets.write(JSONEncoder().encode(PrivateStationAddress(typed: typed.absoluteString, stream: stream, allowsHTTP: login == .login(allowsHTTP: true))), for: key)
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

    // MARK: Backup

    /// Throws when the stations could not be read, so a backup is never silently empty.
    func contents() throws -> RadioLibrary {
        guard canSave else { throw RadioError.cannotSave }
        return library
    }

    func replace(with value: RadioLibrary) throws {
        try change { $0 = value }
    }

    /// Also works when the file could not be read, because the user asked to delete it.
    func erase() throws {
        for station in library.myStations { try? secrets.remove(Self.secretKey(station.id)) }
        canSave = true
        message = nil
        try replace(with: RadioLibrary())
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
