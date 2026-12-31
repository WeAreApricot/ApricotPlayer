import Foundation

/// Everything one visit to the share sheet handed over.
struct SharedBatch: Codable, Equatable, Identifiable, Sendable {
    enum Action: String, Codable, Sendable { case later, library, play }

    struct Content: Codable, Equatable, Sendable {
        var title: String
        var link: URL?
        /// A name inside the folder of the batch.
        var fileName: String?
    }

    var id: UUID
    var date: Date
    var action: Action
    var contents: [Content]
}
