import Foundation

struct DesktopPlaylistMetadata: Codable {
    var thumbnail: String?
    var radioStation: String?
    var iptvChannel: String?
    var isPrivate: Bool?
    var isFolder: Bool?

    enum CodingKeys: String, CodingKey {
        case thumbnail
        case radioStation = "radio_station_id"
        case iptvChannel = "iptv_channel_id"
        case isPrivate = "apricot_private_address"
        case isFolder = "apricot_folder_reference"
    }
}

extension DesktopPlaylistMetadata {
    /// Other programs write these fields too, so a value of another type is only left out.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            thumbnail: try? values.decode(String.self, forKey: .thumbnail),
            radioStation: try? values.decode(String.self, forKey: .radioStation),
            iptvChannel: try? values.decode(String.self, forKey: .iptvChannel),
            isPrivate: try? values.decode(Bool.self, forKey: .isPrivate),
            isFolder: try? values.decode(Bool.self, forKey: .isFolder)
        )
    }
}
