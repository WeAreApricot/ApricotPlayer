import Foundation

protocol VaultTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
    /// Returns a temporary file that the caller owns.
    func download(
        for request: URLRequest,
        progress: @escaping @Sendable (_ received: Int64, _ expected: Int64) -> Void
    ) async throws -> (URL, HTTPURLResponse)
    /// Forgets the cookies of the signed-in session.
    func reset() async
}
