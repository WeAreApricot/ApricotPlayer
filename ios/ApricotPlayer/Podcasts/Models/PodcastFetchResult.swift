import Foundation

enum PodcastFetchResult: Sendable {
    case notModified
    case document(PodcastFeedDocument)
}
