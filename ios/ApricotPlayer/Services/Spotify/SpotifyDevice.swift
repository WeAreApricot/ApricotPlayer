struct SpotifyDevice: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var type: String
    var isActive: Bool

    /// Spotify hides the id of devices that other apps may not control.
    init?(_ device: SpotifyAnswer.Device) {
        guard let id = device.id, !id.isEmpty, device.isRestricted != true else { return nil }
        self.id = id
        name = device.name ?? id
        type = device.type?.lowercased() ?? ""
        isActive = device.isActive ?? false
    }

    var symbol: String {
        switch type {
        case "smartphone": "iphone"
        case "computer": "desktopcomputer"
        case "tv": "tv"
        case "automobile": "car"
        default: "hifispeaker"
        }
    }
}
