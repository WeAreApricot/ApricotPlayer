import Foundation
import Network

/// Computers on this network that let an iPhone control them.
enum RemoteFinder {
    enum Finding: Sendable {
        case computers(Set<NWEndpoint>)
        /// iOS does not let the app see the local network.
        case denied
    }

    /// Reports the computers again every two seconds, because one that did not answer yet may be about to.
    static func search(for time: Duration) -> AsyncStream<Finding> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { stream in
            let browser = NWBrowser(for: .bonjour(type: "_apricot-remote._udp", domain: nil), using: .udp)
            browser.browseResultsChangedHandler = { results, _ in
                stream.yield(.computers(Set(results.map(\.endpoint))))
            }
            browser.stateUpdateHandler = { state in
                // kDNSServiceErr_PolicyDenied
                if case .waiting(.dns(-65570)) = state { stream.yield(.denied) }
            }
            let deadline = Task {
                let end = ContinuousClock.now + time
                while ContinuousClock.now < end, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2))
                    let found = Set(browser.browseResults.map(\.endpoint))
                    if !found.isEmpty { stream.yield(.computers(found)) }
                }
                stream.finish()
            }
            stream.onTermination = { _ in
                deadline.cancel()
                browser.cancel()
            }
            browser.start(queue: .global(qos: .userInitiated))
        }
    }

    /// An address typed by the user, with the port when it is not the usual one.
    static func endpoint(_ text: String) -> NWEndpoint? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":", omittingEmptySubsequences: false)
        guard let first = parts.first, parts.count <= 2, let address = IPv4Address(String(first)) else { return nil }
        guard parts.count == 2 else { return .hostPort(host: .ipv4(address), port: 48631) }
        guard let number = UInt16(parts[1]), let port = NWEndpoint.Port(rawValue: number) else { return nil }
        return .hostPort(host: .ipv4(address), port: port)
    }
}
