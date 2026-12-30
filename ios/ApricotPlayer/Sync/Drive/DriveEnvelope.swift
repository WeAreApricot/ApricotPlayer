import Foundation

/// The readable outside of the state file: who can open it, not what is inside.
struct DriveEnvelope: Decodable {
    private struct Header: Decodable { var version: Int }

    private var version: Int
    private var header: Header?

    var isEncrypted: Bool { header != nil }

    /// Stops at a newer format before anything is asked or changed.
    static func read(_ data: Data) throws -> DriveEnvelope {
        guard let envelope = try? JSONDecoder().decode(Self.self, from: data) else { throw DriveError.damaged }
        guard envelope.version == 1, envelope.header?.version ?? 1 == 1 else { throw DriveError.newerFormat }
        return envelope
    }
}
