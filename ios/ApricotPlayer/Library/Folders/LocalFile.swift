import Foundation

/// A file ready for reading, with the folder whose permission it needs.
struct LocalFile: Sendable, Equatable {
    var url: URL
    /// The chosen folder. An imported file needs no permission.
    var scope: URL?
    var segment: MediaSegment?

    /// Opens the access for as long as the work lasts.
    func withAccess<Result>(isolation: isolated (any Actor)? = #isolation, _ work: () async throws -> Result) async rethrows -> Result {
        let root = scope ?? url
        let hasAccess = root.startAccessingSecurityScopedResource()
        defer { if hasAccess { root.stopAccessingSecurityScopedResource() } }
        return try await work()
    }
}
