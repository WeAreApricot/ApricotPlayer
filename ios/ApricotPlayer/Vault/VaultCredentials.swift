import Foundation

struct VaultCredentials: Codable, Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let email: String
    let password: String

    // Keeps the account out of logs, crash messages and debugger dumps.
    var description: String { "VaultCredentials" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}
