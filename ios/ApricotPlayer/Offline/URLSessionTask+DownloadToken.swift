import Foundation

extension URLSessionTask {
    /// The system keeps the description of a background task when the app is relaunched.
    var downloadToken: UUID? { taskDescription.flatMap(UUID.init(uuidString:)) }
}
