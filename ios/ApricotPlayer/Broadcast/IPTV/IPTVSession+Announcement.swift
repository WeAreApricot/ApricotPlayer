import Foundation

extension IPTVSession {
    /// Says the result of a refresh the user asked for, or returns the error to show.
    func announceRefresh() -> String? {
        guard !isClosed else { return nil }
        if case .failed(let message) = phase { return message }
        if let guideMessage { return guideMessage }
        BroadcastAnnouncement.post(String(localized: "Seznam predvajanja je osvežen. Število vnosov: \(channels.count)."))
        return nil
    }
}
