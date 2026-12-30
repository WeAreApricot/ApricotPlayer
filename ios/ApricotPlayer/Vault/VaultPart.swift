import Foundation

/// One recording of a title: a film, or a file inside a season package.
struct VaultPart: Hashable, Sendable {
    let number: VaultTitle.ID
    /// The name inside the package. `nil` for a title with a single file.
    var member: String?

    /// The same for a download and a stream, so both share the position, bookmarks and favourites.
    var trackID: Track.ID { member.map { "audiovault:\(number):\($0)" } ?? "audiovault:\(number)" }

    /// Names the recording in lists and history. The player finds the media by itself.
    var url: URL {
        var parts = URLComponents(url: VaultAddress.download(number), resolvingAgainstBaseURL: false)
        parts?.fragment = member
        return parts?.url ?? VaultAddress.download(number)
    }

    func track(name: String, title: VaultTitle, group: String = "", url: URL? = nil) -> Track {
        let details = member == nil ? [VaultFiles.folderName] : [title.name, group]
        return Track(
            title: name, url: url ?? self.url, subtitle: details.filter { $0.isEmpty == false }.joined(separator: ", "),
            kind: .audioVault, id: trackID
        )
    }
}

extension VaultPart {
    /// `nil` for a track from elsewhere.
    init?(_ track: Track) {
        guard track.kind == .audioVault else { return nil }
        if VaultAddress.isTrusted(track.url) {
            let path = track.url.pathComponents
            guard path.count == 3, path[1] == "download", Self.isNumber(path[2]) else { return nil }
            self.init(number: path[2], member: track.url.fragment(percentEncoded: false))
        } else {
            // A download that is no longer on the device keeps its identity.
            let parts = track.id.split(separator: ":", maxSplits: 2).map(String.init)
            guard parts.count >= 2, parts[0] == "audiovault", Self.isNumber(parts[1]) else { return nil }
            self.init(number: parts[1], member: parts.count == 3 ? parts[2] : nil)
        }
    }

    private static func isNumber(_ text: String) -> Bool {
        text.isEmpty == false && text.allSatisfy { $0.isASCII && $0.isNumber }
    }
}

extension VaultPackage {
    func tracks(of title: VaultTitle) -> [Track] {
        entries.map { entry in
            VaultPart(number: number, member: entry.name).track(name: entry.parts.stem, title: title, group: entry.parts.group)
        }
    }
}
