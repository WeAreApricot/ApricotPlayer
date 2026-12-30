import Foundation

protocol VaultTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
    /// Returns a temporary file that the caller owns. A stop in the middle throws `VaultInterruption` when it can continue.
    func download(
        for request: URLRequest,
        resuming: Data?,
        progress: @escaping @Sendable (_ received: Int64, _ expected: Int64) -> Void
    ) async throws -> (URL, HTTPURLResponse)
    /// Returns as soon as the server answers. The content follows piece by piece.
    /// - Parameter isShort: A small answer that must not wait behind a long one.
    func stream(for request: URLRequest, isShort: Bool) async throws -> (VaultOpening.Chunks, HTTPURLResponse)
    /// Forgets the cookies of the signed-in session.
    func reset() async
}
