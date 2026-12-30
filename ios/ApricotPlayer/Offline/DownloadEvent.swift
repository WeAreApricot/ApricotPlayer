import Foundation

enum DownloadEvent: Sendable {
    case progress(token: UUID, DownloadProgress)
    case staged(token: UUID, URL)
    case assetLocation(token: UUID, path: String)
    case assetFinished(token: UUID)
    case failed(token: UUID, DownloadFailure, resumeData: Data?)
    case backgroundEventsFinished(identifier: String)
}
