import Foundation

struct DownloadRequest: Equatable, Sendable {
    var token: UUID
    var url: URL
    var title: String
    var medium: DownloadMedium
    var resumeData: Data?
}
