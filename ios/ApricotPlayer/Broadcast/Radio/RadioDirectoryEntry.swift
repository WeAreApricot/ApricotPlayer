import Foundation

struct RadioDirectoryEntry: Decodable, Equatable, Identifiable, Sendable {
    var name: String
    var stationCount: Int
    var countryCode: String
    var country: String

    var id: String { "\(countryCode)|\(country)|\(name)" }

    private enum CodingKeys: String, CodingKey {
        case name, stationcount, country, countryCode = "iso_3166_1"
    }

    init(name: String, stationCount: Int = 0, countryCode: String = "", country: String = "") {
        self.name = name
        self.stationCount = stationCount
        self.countryCode = countryCode
        self.country = country
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = ((try? values.decode(String.self, forKey: .name)) ?? "").trimmed
        stationCount = (try? values.decode(Int.self, forKey: .stationcount)) ?? 0
        countryCode = (try? values.decode(String.self, forKey: .countryCode)) ?? ""
        country = (try? values.decode(String.self, forKey: .country)) ?? ""
    }

    func category(in directory: RadioDirectory) -> RadioCategory {
        switch directory {
        case .countries: .country(code: countryCode, name: name)
        case .regions: .region(country: country, name: name)
        case .languages: .language(name)
        case .tags: .tag(name)
        case .codecs: .codec(name)
        }
    }
}
