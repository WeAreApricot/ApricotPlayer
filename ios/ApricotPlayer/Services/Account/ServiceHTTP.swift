import Foundation

/// The network of the online services. It keeps no cookies or cache and refuses
/// redirects, so a token never goes elsewhere. Tests replace `send`.
struct ServiceHTTP: Sendable {
    var send: @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    static let live = ServiceHTTP { request in
        do {
            return try await DriveHTTP.live.send(request)
        } catch is DriveError {
            throw ServiceError.offline
        }
    }
}
