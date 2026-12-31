import AVFoundation
import ObjectiveC
import Synchronization
import UniformTypeIdentifiers

/// Gives the system player a recording from `VaultSpool`. The player asks for parts of an address that only this class knows.
final class VaultLoader: NSObject, AVAssetResourceLoaderDelegate, Sendable {
    private struct State {
        var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]
        var order = 0
        var failure: VaultError?
    }

    /// The system calls the delegate and expects answers on any queue, but its request is not marked for that.
    private struct Request: @unchecked Sendable {
        let value: AVAssetResourceLoadingRequest
    }

    nonisolated(unsafe) private static var key: UInt8 = 0
    private static let piece = 256 * 1024

    private let spool: VaultSpool
    private let state = Mutex(State())

    init(_ spool: VaultSpool) { self.spool = spool }

    deinit {
        state.withLock { $0.tasks.values.forEach { $0.cancel() } }
        Task { [spool] in await spool.close() }
    }

    /// The asset keeps the loader, and the end of the asset also ends the transfer.
    static func asset(for spool: VaultSpool, info: VaultSpool.Info) -> AVURLAsset? {
        guard let url = URL(string: "apricot-audiovault://recording/audio.\(info.fileExtension)") else { return nil }
        let asset = AVURLAsset(url: url)
        let loader = VaultLoader(spool)
        asset.resourceLoader.setDelegate(loader, queue: .global(qos: .userInitiated))
        objc_setAssociatedObject(asset, &key, loader, .OBJC_ASSOCIATION_RETAIN)
        return asset
    }

    /// Why the recording stopped. The system player only says that it did.
    static func failure(of asset: AVAsset?) -> VaultError? {
        guard let asset, let loader = objc_getAssociatedObject(asset, &key) as? VaultLoader else { return nil }
        return loader.state.withLock { $0.failure }
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        let id = ObjectIdentifier(loadingRequest)
        let request = Request(value: loadingRequest)
        state.withLock { state in
            state.order += 1
            let order = state.order
            state.tasks[id] = Task { [weak self, spool] in
                do {
                    try await Self.answer(request, from: spool, order: order)
                    request.value.finishLoading()
                } catch {
                    if VaultError.isCancellation(error) == false { self?.state.withLock { $0.failure = .from(error) } }
                    if request.value.isCancelled == false { request.value.finishLoading(with: error) }
                }
                self?.state.withLock { $0.tasks[id] = nil }
            }
        }
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        state.withLock { $0.tasks.removeValue(forKey: ObjectIdentifier(loadingRequest)) }?.cancel()
    }

    private static func answer(_ request: Request, from spool: VaultSpool, order: Int) async throws {
        let info = try await spool.prepare()
        if let details = request.value.contentInformationRequest {
            // An audiobook is an ordinary MPEG-4 file with another name.
            details.contentType = UTType(filenameExtension: info.fileExtension == "m4b" ? "m4a" : info.fileExtension)?.identifier
            details.contentLength = info.length
            details.isByteRangeAccessSupported = true
        }
        guard let data = request.value.dataRequest else { return }
        let end = data.requestsAllDataToEndOfResource
            ? info.length : min(data.requestedOffset + Int64(data.requestedLength), info.length)
        var offset = data.currentOffset
        while offset < end {
            try Task.checkCancellation()
            let piece = try await spool.read(at: offset, upTo: Int(min(Int64(Self.piece), end - offset)), order: order)
            guard piece.isEmpty == false else { return }
            try Task.checkCancellation()
            data.respond(with: piece)
            offset += Int64(piece.count)
        }
    }
}
