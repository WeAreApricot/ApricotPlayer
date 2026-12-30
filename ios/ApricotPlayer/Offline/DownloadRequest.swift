import Foundation

struct DownloadRequest: Equatable, Sendable {
    var token: UUID
    var url: URL
    var title: String
    var medium: DownloadMedium
    var resumeData: Data?
    var allowsCellular = true
    /// The login of a private feed. Only the system transfer receives it; it is never saved here.
    var authorization: String?
}
