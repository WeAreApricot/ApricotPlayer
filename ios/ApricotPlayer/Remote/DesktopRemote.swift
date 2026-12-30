import CryptoKit
import Foundation
import Network

/// A session lives only as long as the opt-in Windows receiver. No discovery, account or cloud relay.
struct DesktopRemote: Sendable {
    enum Command: String, Sendable {
        case ping, play, pause, next, previous, forward, back
    }

    let address: IPv4Address
    private let key: SymmetricKey

    init?(_ code: String) {
        let parts = code.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let host = IPv4Address(String(parts[0])),
              let bytes = Data(base64Encoded: String(parts[1])), bytes.count == 16 else { return nil }
        let ip = host.rawValue
        switch (ip[0], ip[1]) {
        case (10, _), (172, 16...31), (192, 168): break
        default: return nil
        }
        address = host
        key = SymmetricKey(data: bytes)
    }

    func packet(_ command: Command, step: Int) -> Data {
        let seconds = PlaybackPreferences.sliderStepChoices.contains(step) ? step : 30
        let body = "AP1 \(Int(Date.now.timeIntervalSince1970)) \(UUID().uuidString) \(command.rawValue) \(seconds)"
        let tag = HMAC<SHA256>.authenticationCode(for: Data(body.utf8), using: key)
        return Data("\(body) \(Data(tag).base64EncodedString())".utf8)
    }

    func accepts(_ response: Data, for request: Data) -> Bool {
        HMAC<SHA256>.isValidAuthenticationCode(response, authenticating: Data("OK ".utf8) + request, using: key)
    }

    func send(_ command: Command, step: Int) async -> Bool {
        let request = packet(command, step: step)
        let connection = NWConnection(host: .ipv4(address), port: 48631, using: .udp)
        let (responses, sink) = AsyncStream<Bool>.makeStream()
        let timeout = Task {
            try? await Task.sleep(for: .seconds(command == .ping ? 15 : 3))
            sink.finish()
        }
        defer {
            timeout.cancel()
            connection.cancel()
            sink.finish()
        }
        connection.stateUpdateHandler = { state in
            if case .failed = state { sink.finish() }
        }
        connection.start(queue: .global(qos: .userInitiated))
        connection.send(content: request, completion: .contentProcessed { error in
            if error != nil { sink.finish() }
        })
        connection.receiveMessage { data, _, _, _ in
            if let data { sink.yield(accepts(data, for: request)) }
            sink.finish()
        }
        for await success in responses { return success }
        return false
    }
}
