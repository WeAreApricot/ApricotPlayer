import Foundation

/// What the shared sync engine reports about its state.
struct DriveState: Decodable, Sendable {
    let device: String
    let name: String
    let encrypt: Bool
    /// Names the recovery key among the secrets, on the device that made it.
    let code: String?
    let categories: Set<SyncCategory>
    let devices: [String: DriveDevice]
    let last: Date?
    let copied: Date?
    let conflicts: [DriveConflict]
}

struct DriveDevice: Decodable, Equatable, Sendable {
    let name: String
    let system: String
    let version: String
    let last: Date
    let approved: Bool

    var systemName: String {
        switch system {
        case "ios": "iPhone"
        case "macos": "Mac"
        case "windows": "Windows"
        default: system
        }
    }
}

/// The same record, changed here and on another device since the last sync.
struct DriveConflict: Decodable, Equatable, Identifiable, Sendable {
    enum Choice: String, Encodable, Sendable { case local, remote, both }

    struct Side: Decodable, Equatable, Sendable {
        let changed: Double
        let value: JSONValue?

        enum CodingKeys: String, CodingKey { case value, changed = "changed_ms" }

        var date: Date { Date(timeIntervalSince1970: changed / 1000) }
    }

    let category: SyncCategory
    let key: String
    let local: Side
    let remote: Side

    var id: String { "\(category.rawValue)|\(key)" }
    /// Two versions of a playlist can both stay, under two names.
    var canKeepBoth: Bool { category == .playlists && local.value != nil && remote.value != nil }

    private var value: JSONValue? { local.value ?? remote.value }

    var title: String {
        if category == .positions { return URL(string: key)?.lastPathComponent ?? key }
        let name = value?["name"]?.text ?? value?["title"]?.text ?? ""
        return name.isEmpty ? String(localized: "Brez naslova") : name
    }

    /// The same record in a comparison of the phone's lists.
    var record: SyncKey? {
        let media = value?["media"] ?? value
        let address = media.flatMap { DesktopRow.address($0, hiding: []) }
        let key: String? = switch category {
        case .positions: SyncAddress.portable(key)
        case .playlists: value?["title"]?.text
        case .bookmarks: value.flatMap { value in address.map { DesktopRow.bookmarkKey(value, address: $0) } }
        case .favorites, .later, .history: address
        }
        return key.map { SyncKey(category: category, key: $0) }
    }

    func summary(of side: Side) -> String {
        guard let value = side.value else { return String(localized: "Izbrisano") }
        return switch category {
        case .playlists: SyncValue.playlist(value["items"]?.items?.map { _ in "" } ?? []).summary
        case .bookmarks:
            SyncValue.bookmark(address: "", seconds: value["position"]?.seconds ?? 0, name: value["name"]?.text ?? "").summary
        case .positions: SyncValue.position(value.seconds ?? 0).summary
        case .favorites, .later, .history: SyncValue.item.summary
        }
    }
}
