import CommonCrypto
import CryptoKit
import Foundation

/// The pairing code shown by ApricotPlayer on the computer. It never travels: both sides derive the same key from it.
/// `phone_remote.rs` is the other side.
struct RemoteCode: Equatable, Sendable {
    static let length = 12
    let letters: String

    /// Accepts any case, spaces and dashes. The code never has 0, 1, I or O.
    init?(_ text: String) {
        let letters = text.uppercased().filter { !$0.isWhitespace && !$0.isPunctuation && !$0.isSymbol }
        guard letters.count == Self.length, letters.allSatisfy({ "23456789ABCDEFGHJKLMNPQRSTUVWXYZ".contains($0) }) else { return nil }
        self.letters = letters
    }

    /// Slow on purpose, so a recorded packet does not help in guessing the code.
    func key() -> SymmetricKey? {
        let password = Array(letters.utf8CString.dropLast())
        let salt = Array("ApricotPlayer remote v2".utf8)
        var key = [UInt8](repeating: 0, count: 32)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.count, salt, salt.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 100_000, &key, key.count)
        return status == kCCSuccess ? SymmetricKey(data: key) : nil
    }
}

/// Seals requests and opens answers. Each direction has its own label.
struct RemoteSeal: Sendable {
    private static let magic = Data("AP2".utf8)
    private static let fromPhone = Data("ApricotPlayer remote v2 phone".utf8)
    private static let fromComputer = Data("ApricotPlayer remote v2 computer".utf8)
    let key: SymmetricKey

    func packet(_ request: RemoteRequest) -> Data? {
        guard let body = try? JSONEncoder().encode(request),
              let box = try? ChaChaPoly.seal(body, using: key, authenticating: Self.fromPhone) else { return nil }
        return Self.magic + box.combined
    }

    func answer(_ packet: Data) -> RemoteAnswer? {
        guard packet.starts(with: Self.magic),
              let box = try? ChaChaPoly.SealedBox(combined: Data(packet.dropFirst(Self.magic.count))),
              let body = try? ChaChaPoly.open(box, using: key, authenticating: Self.fromComputer) else { return nil }
        return try? JSONDecoder().decode(RemoteAnswer.self, from: body)
    }
}

enum DesktopCommand: Equatable, Sendable {
    case status, play, pause, next, previous
    case jump(Double)
    case seek(Double)

    var name: String {
        switch self {
        case .status: "status"
        case .play: "play"
        case .pause: "pause"
        case .next: "next"
        case .previous: "previous"
        case .jump: "seek_by"
        case .seek: "seek_to"
        }
    }

    var seconds: Double {
        switch self {
        case .jump(let seconds), .seek(let seconds): seconds
        default: 0
        }
    }

    /// The commands still to be sent after this one. A newer position or state replaces an older one, and jumps add up.
    func added(to pending: [Self]) -> [Self] {
        switch self {
        case .play, .pause:
            return pending.filter { $0 != .play && $0 != .pause } + [self]
        case .seek:
            return pending.filter { $0.name != name && $0.name != Self.jump(0).name } + [self]
        case .jump(let seconds):
            if case .jump(let earlier) = pending.last { return pending.dropLast() + [.jump(earlier + seconds)] }
            return pending + [self]
        case .status, .next, .previous:
            return pending + [self]
        }
    }
}

struct RemoteRequest: Encodable, Sendable {
    var id = UUID().uuidString
    /// From the last answer. The computer refuses a command with an old one.
    var stamp: String
    let command: String
    let seconds: Double
}

struct RemoteAnswer: Decodable, Equatable, Sendable {
    struct Playing: Decodable, Equatable, Sendable {
        var title: String
        var artist: String
        var position: Double
        var duration: Double?
        var paused: Bool
    }

    let id: String
    let stamp: String
    let accepted: Bool
    let computer: String
    let playing: Playing?
}
