import Foundation

/// Files whose content may still be on a server.
enum CloudFile {
    static let keys: Set<URLResourceKey> = [
        .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey, .fileSizeKey,
        .fileAllocatedSizeKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey
    ]

    /// True when opening the file has to download it first.
    static func isRemote(_ values: URLResourceValues) -> Bool {
        if values.isUbiquitousItem == true { return values.ubiquitousItemDownloadingStatus == .notDownloaded }
        // Other providers show the full size, but no space is used yet.
        return (values.fileSize ?? 0) > 0 && values.fileAllocatedSize == 0
    }

    /// A coordinated read asks any provider for the whole file and waits for it.
    static func download(_ url: URL) async throws {
        // `cancel` is documented as safe from any thread, which the type does not state.
        nonisolated(unsafe) let coordinator = NSFileCoordinator()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                coordinator.coordinate(with: [.readingIntent(with: url)], queue: OperationQueue()) { error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                }
            }
        } onCancel: {
            coordinator.cancel()
        }
        try Task.checkCancellation()
    }
}
