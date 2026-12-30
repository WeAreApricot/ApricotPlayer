import Foundation

/// Chosen files, read once. Encrypted backups wait here for their secret.
struct SyncImport: Identifiable, Sendable {
    enum Part: Sendable {
        case ready(DesktopData)
        case locked(name: String, archive: Data)
    }

    let id = UUID()
    /// In the order of choice: a later file replaces the same category.
    var parts: [Part]

    var lockedNames: [String] {
        parts.compactMap { if case .locked(let name, _) = $0 { name } else { nil } }
    }
}
