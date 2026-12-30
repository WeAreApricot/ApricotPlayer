import Foundation

/// A track whose tempo can be measured from a file.
struct TempoSource: Sendable {
    let track: Track
    /// `nil` for a file in a chosen folder, which has to be opened first.
    let file: URL?

    /// `nil` for streams and for recordings that are not on the device.
    @MainActor
    init?(_ track: Track, library: Library) {
        guard !track.isLive else { return nil }
        if FolderLocation(track.url) != nil {
            file = nil
        } else {
            let url = library.resolvedURL(for: track)
            guard url.isFileURL else { return nil }
            file = url
        }
        self.track = track
    }
}
