import Foundation
import UniformTypeIdentifiers

extension NSItemProvider {
    /// The recording inside, if there is one.
    var mediaType: UTType? {
        (registeredContentTypes(conformingTo: .audio) + registeredContentTypes(conformingTo: .movie)).first
    }

    nonisolated(nonsending) func webAddress() async -> URL? {
        guard canLoadObject(ofClass: URL.self) else { return nil }
        return await withCheckedContinuation { continuation in
            _ = loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
        }
    }

    /// Copies the recording into the draft. The system deletes the offered file as soon as the handler returns.
    nonisolated(nonsending) func copy(_ type: UTType, into draft: ShareInbox.Draft, number: Int) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            _ = loadFileRepresentation(for: type) { url, _, error in
                continuation.resume(with: Result {
                    guard let url else { throw error ?? CocoaError(.fileReadUnknown) }
                    let known = UTType(filenameExtension: url.pathExtension)
                    let isMedia = known.map { $0.conforms(to: .audio) || $0.conforms(to: .movie) } ?? false
                    guard let suffix = isMedia ? url.pathExtension : type.preferredFilenameExtension else {
                        throw CocoaError(.fileReadUnsupportedScheme)
                    }
                    return try draft.add(url, number: number, fileExtension: suffix)
                })
            }
        }
    }
}
