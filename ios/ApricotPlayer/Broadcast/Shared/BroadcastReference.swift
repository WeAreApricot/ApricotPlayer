import CryptoKit
import Foundation

/// The address a private item has in the library: which source and which item,
/// never where it is or who may open it.
enum BroadcastReference: Equatable {
    static let scheme = "apricot-iptv"

    case station(String)
    /// An item of a playlist or a portal, by a digest of its lasting id.
    case item(source: String, digest: String)
    /// An Xtream item: its address is made from the saved login.
    case provider(source: String, kind: ChannelKind, id: String, fileExtension: String)

    var url: URL {
        var parts = URLComponents()
        parts.scheme = Self.scheme
        switch self {
        case .station(let id):
            parts.host = "radio"
            parts.path = "/\(id)"
        case .item(let source, let digest):
            parts.host = source
            parts.path = "/\(digest)"
        case .provider(let source, let kind, let id, let fileExtension):
            parts.host = source
            parts.path = "/\(kind.rawValue)/\(id)" + (fileExtension.isEmpty ? "" : ".\(fileExtension)")
        }
        // Every part is an identifier made here or checked by the parser.
        guard let url = parts.url else { preconditionFailure("Invalid broadcast reference") }
        return url
    }

    init?(_ url: URL) {
        guard url.scheme == Self.scheme, let host = url.host(), !host.isEmpty else { return nil }
        let path = url.path().split(separator: "/").map(String.init)
        switch path.count {
        case 1:
            self = host == "radio" ? .station(path[0]) : .item(source: host, digest: path[0])
        case 2:
            guard let kind = ChannelKind(rawValue: path[0]) else { return nil }
            let name = path[1].split(separator: ".", maxSplits: 1).map(String.init)
            guard let id = name.first, name.allSatisfy(\.isProviderToken) else { return nil }
            self = .provider(source: host, kind: kind, id: id, fileExtension: name.count == 2 ? name[1] : "")
        default:
            return nil
        }
    }

    /// A film or an episode, which has a length and a position.
    static func isOnDemand(_ url: URL) -> Bool {
        guard case .provider(_, let kind, _, _) = BroadcastReference(url) else { return false }
        return kind != .live
    }

    static func digest(_ id: String) -> String {
        SHA256.hash(data: Data(id.utf8)).prefix(16).map { byte in
            let text = String(byte, radix: 16)
            return text.count == 1 ? "0" + text : text
        }.joined()
    }
}

extension String {
    /// Ids and file types a provider sends become parts of an address.
    var isProviderToken: Bool {
        !isEmpty && utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }
    }
}
