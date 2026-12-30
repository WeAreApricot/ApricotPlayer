import Foundation

/// A station of Radio Browser, or one the user added.
struct Station: Codable, Equatable, Identifiable, Sendable {
    static let customPrefix = "my-"

    var stationuuid = ""
    var name = ""
    var url = ""
    var urlResolved = ""
    var homepage = ""
    var tags = ""
    var country = ""
    var countrycode = ""
    var state = ""
    var language = ""
    var codec = ""
    var bitrate = 0
    var votes = 0
    var clickcount = 0
    var lastcheckok = 0
    /// The address of a custom station holds a login and is in the Keychain.
    var hasPrivateAddress = false

    enum CodingKeys: String, CodingKey {
        case stationuuid, name, url, homepage, tags, country, countrycode, state, language, codec, bitrate, votes, clickcount, lastcheckok
        case urlResolved = "url_resolved"
        case hasPrivateAddress = "apricot_private_address"
    }

    var id: String { stationuuid }
    var isCustom: Bool { stationuuid.hasPrefix(Self.customPrefix) }

    /// The catalog gives the listed address and the one it leads to; a secure one is better.
    var streamURL: URL? {
        let addresses = [urlResolved, url].compactMap(URL.web).filter { $0.user() == nil && $0.password() == nil }
        return addresses.first(where: \.isSecure) ?? addresses.first
    }

    var quality: String {
        [codec, bitrate > 0 ? "\(bitrate) kbps" : ""].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The playable item. A private address is only referred to, and its kind
    /// keeps it out of history and sync, as for a private IPTV channel.
    func track(showsQuality: Bool = false) -> Track? {
        let address = hasPrivateAddress ? BroadcastReference.station(stationuuid).url : streamURL
        guard let address else { return nil }
        let place = isCustom ? String(localized: "Moja postaja") : country
        let subtitle = [place, showsQuality ? quality : ""].filter { !$0.isEmpty }.joined(separator: ", ")
        return Track(title: name, url: address, subtitle: subtitle, kind: hasPrivateAddress ? .iptv : .radio, id: "radio:\(stationuuid)")
    }

    /// Rows with one lasting id each. Stations that share a name also say
    /// their codec and bit rate, so they can be told apart.
    static func rows(_ stations: [Station]) -> [StationRowItem] {
        let names = Dictionary(grouping: stations) { $0.name.lowercased() }.mapValues(\.count)
        return stations.compactMap { station in
            station.track(showsQuality: names[station.name.lowercased(), default: 0] > 1).map {
                StationRowItem(station: station, track: $0)
            }
        }
    }
}

extension Station {
    /// Catalog fields may be missing, `null` or of another type.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String { (try? values.decode(String.self, forKey: key)) ?? "" }
        func number(_ key: CodingKeys) -> Int { (try? values.decode(Int.self, forKey: key)) ?? 0 }
        self.init(
            stationuuid: text(.stationuuid),
            // Some names start with a tab, which would be read before the name.
            name: text(.name).split(whereSeparator: \.isWhitespace).joined(separator: " "),
            url: text(.url), urlResolved: text(.urlResolved), homepage: text(.homepage), tags: text(.tags),
            country: text(.country), countrycode: text(.countrycode), state: text(.state), language: text(.language),
            codec: text(.codec), bitrate: number(.bitrate), votes: number(.votes), clickcount: number(.clickcount),
            lastcheckok: number(.lastcheckok),
            hasPrivateAddress: (try? values.decode(Bool.self, forKey: .hasPrivateAddress)) ?? false
        )
    }
}
