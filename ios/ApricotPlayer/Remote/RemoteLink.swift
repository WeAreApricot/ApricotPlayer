import CryptoKit
import Foundation
import Network

/// One conversation with one computer. A lost packet is sent again, and the computer runs each command once.
actor RemoteLink {
    private let connection: NWConnection
    private let seal: RemoteSeal
    private var stamp = ""
    private var waiting: [String: (attempt: UUID, answer: CheckedContinuation<RemoteAnswer?, Never>)] = [:]
    private var isClosed = false

    init(to endpoint: NWEndpoint, key: SymmetricKey) {
        connection = NWConnection(to: endpoint, using: .udp)
        seal = RemoteSeal(key: key)
    }

    func start() {
        receive()
        connection.start(queue: .global(qos: .userInitiated))
    }

    func close() {
        isClosed = true
        connection.cancel()
        for entry in waiting.values { entry.answer.resume(returning: nil) }
        waiting = [:]
    }

    /// `nil` when the computer did not answer. An answer that is not `accepted` means the command did not run.
    func ask(_ command: DesktopCommand, attempts: Int = 3) async -> RemoteAnswer? {
        var request = RemoteRequest(stamp: stamp, command: command.name, seconds: command.seconds)
        var last: RemoteAnswer?
        for _ in 0..<attempts {
            guard !isClosed, !Task.isCancelled else { return nil }
            guard let answer = await exchange(request) else { continue }
            last = answer
            stamp = answer.stamp
            if answer.accepted { return answer }
            // The first command, or one after a pause, has an old stamp. The answer brought a new one.
            request.stamp = answer.stamp
        }
        return last
    }

    private func exchange(_ request: RemoteRequest) async -> RemoteAnswer? {
        guard let packet = seal.packet(request) else { return nil }
        let attempt = UUID()
        return await withCheckedContinuation { answer in
            waiting[request.id] = (attempt, answer)
            connection.send(content: packet, completion: .idempotent)
            Task {
                try? await Task.sleep(for: .seconds(1))
                expire(request.id, attempt)
            }
        }
    }

    private func expire(_ id: String, _ attempt: UUID) {
        guard waiting[id]?.attempt == attempt else { return }
        waiting.removeValue(forKey: id)?.answer.resume(returning: nil)
    }

    private func receive() {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            Task { await self.received(data, failed: error != nil) }
        }
    }

    private func received(_ data: Data?, failed: Bool) async {
        if let data, let answer = seal.answer(data) {
            waiting.removeValue(forKey: answer.id)?.answer.resume(returning: answer)
        }
        // A computer that closed ApricotPlayer reports an error for every packet.
        if failed { try? await Task.sleep(for: .milliseconds(200)) }
        if !isClosed { receive() }
    }
}
