import ApricotVault
import Foundation

/// Calls the desktop's sync engine, built by ios/VaultBridge. A call works on
/// a folder of desktop files, never touches the network and can take a second,
/// so it must stay off the main actor.
enum DriveBridge {
    struct Request: Encodable, Sendable {
        struct Secret: Encodable, Sendable {
            var text: String
            var recovery: Bool
        }

        struct Edit: Encodable, Sendable {
            var name: String?
            var categories: Set<SyncCategory>?
            var encrypt: Bool?
            var secret: Secret?
            var remoteID: String?
            var copyFailed = false

            enum CodingKeys: String, CodingKey {
                case name, categories, encrypt, secret, remoteID = "remote_id", copyFailed = "copy_failed"
            }
        }

        struct Remote: Encodable, Sendable {
            var id: String
            var superseded: [String]
            var file: String
        }

        struct Backup: Encodable, Sendable {
            var id: String
            var name: String
            var created: String
            var size: String?

            enum CodingKeys: String, CodingKey { case id, name, size, created = "created_time" }
        }

        struct Run: Encodable, Sendable {
            var job: Job
            var remote: Remote?
            var backups: [Backup] = []
            var outbox: String
        }

        var root: String
        var secrets: [String: String] = [:]
        var edit: Edit?
        var run: Run?
    }

    enum Job: Encodable, Equatable, Sendable {
        case sync
        case approve(device: String)
        case resolve(index: Int, key: String, DriveConflict.Choice)

        private enum CodingKeys: String, CodingKey { case kind, device, index, key, decision }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .sync:
                try container.encode("sync", forKey: .kind)
            case .approve(let device):
                try container.encode("approve", forKey: .kind)
                try container.encode(device, forKey: .device)
            case .resolve(let index, let key, let choice):
                try container.encode("resolve", forKey: .kind)
                try container.encode(index, forKey: .index)
                try container.encode(key, forKey: .key)
                try container.encode(choice, forKey: .decision)
            }
        }
    }

    struct Answer: Decodable, Sendable {
        struct Copy: Decodable, Sendable {
            var name: String
            var file: String
        }

        var error: String?
        var message: String?
        var published: String?
        var copies: [Copy]
        var trash: [String]
        var secrets: [String: String]
        var state: DriveState?
    }

    static func call(_ request: Request) throws -> (answer: Answer, state: DriveState) {
        let body = try JSONEncoder().encode(request)
        var bytes: UnsafeMutablePointer<UInt8>?
        var count = 0
        body.withUnsafeBytes {
            apricot_sync($0.bindMemory(to: UInt8.self).baseAddress, $0.count, &bytes, &count)
        }
        guard let bytes else { throw DriveError.local }
        // Erased when it is released, because it can hold the password.
        let data = Data(bytesNoCopy: bytes, count: count, deallocator: .custom { bytes, count in
            apricot_vault_free(bytes.assumingMemoryBound(to: UInt8.self), count)
        })
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom(date)
        guard let answer = try? decoder.decode(Answer.self, from: data) else { throw DriveError.local }
        if let error = answer.error { throw DriveError(bridge: error) }
        guard let state = answer.state else { throw DriveError.local }
        return (answer, state)
    }

    /// The desktop writes up to nine digits after the seconds.
    @Sendable private static func date(from decoder: any Decoder) throws -> Date {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        let whole = text.replacing(/\.[0-9]+/, with: "", maxReplacements: 1)
        guard let date = try? Date(whole, strategy: .iso8601) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a date")
        }
        return date
    }
}
