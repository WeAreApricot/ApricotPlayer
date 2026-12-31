import Foundation

struct DownloadRecord: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var track: Track
    var medium: DownloadMedium
    var state: DownloadState
    var hasAuthorizedHLS = false
    /// Identifies one attempt. It is also the task description and the file name, so late events and
    /// files that outlive the process can be matched to the attempt that produced them.
    var token: UUID?
    /// File name in the media directory. Container paths change between installations.
    var fileName: String?
    /// Path relative to the home directory. The system chooses the location of HLS packages.
    var assetPath: String?
    var byteCount: Int64?
    var completedAt: Date?
    /// Started by a podcast's own rule, which may later remove it again. Optional for older lists.
    var isAutomatic: Bool?
    var wifiOnly: Bool?

    init(id: UUID = UUID(), track: Track, medium: DownloadMedium, state: DownloadState) {
        self.id = id
        self.track = track
        self.medium = medium
        self.state = state
    }

    var needsAttention: Bool {
        switch state {
        case .awaitingAuthorization, .cancelled, .failed: true
        case .downloading, .completed: false
        }
    }

    var canRetry: Bool {
        switch state {
        case .cancelled: true
        case .failed(let failure): failure.canRetry
        case .awaitingAuthorization, .downloading, .completed: false
        }
    }
}
