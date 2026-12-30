import Foundation
import Synchronization

/// Servers of the transport tests. The host selects the answer, and every
/// request that would leave the phone is remembered.
final class TransportURLProtocol: URLProtocol {
    static let sent = Mutex<[URL]>([])

    /// The addresses that a host received.
    static func requests(to host: String) -> [String] {
        sent.withLock { $0.filter { $0.host() == host }.map(\.absoluteString) }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let host = url.host() else { return }
        Self.sent.withLock { $0.append(url) }
        // `downgrade-NAME` sends the request on to NAME over HTTP.
        if host.hasPrefix("downgrade-") { return redirect(to: "http://\(host.dropFirst(10))\(url.path())") }
        if host.hasPrefix("move-") { return redirect(to: "https://\(host.dropFirst(5))\(url.path())") }
        if host.hasPrefix("plain"), url.scheme == "https" {
            client?.urlProtocol(self, didFailWithError: URLError(.secureConnectionFailed))
            return
        }
        switch url.pathExtension {
        case "m3u8" where host.hasPrefix("mixed"):
            answer("application/vnd.apple.mpegurl", "#EXTM3U\n#EXT-X-TARGETDURATION:6\nhttp://\(host)/part.ts?token=X\n")
        case "m3u8" where host.hasPrefix("qualities") && url.lastPathComponent == "1.m3u8":
            answer("application/vnd.apple.mpegurl", "#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",NAME=\"a\",URI=\"sound.m3u8\"\n"
                + "#EXT-X-STREAM-INF:BANDWIDTH=1\nlow.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=2\nhttps://mixed-\(host)/high.m3u8\n")
        case "m3u8" where !host.contains("nohls"):
            answer("application/vnd.apple.mpegurl", "#EXTM3U\n#EXT-X-TARGETDURATION:6\npart.ts\n")
        case "m3u8": answer("text/html", "", status: 404)
        case "ts": answer("video/mp2t", "G" + String(repeating: "\u{0}", count: 187) + "G")
        case "pls": answer("audio/x-scpls", "[playlist]\nFile1=http://\(host)/live\n")
        case "html": answer("text/html", "<html></html>")
        default: answer("audio/mpeg", "ID3" + String(repeating: "x", count: 5000))
        }
    }

    private func redirect(to address: String) {
        guard let url = request.url, let target = URL(string: address),
              let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": address]) else { return }
        client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func answer(_ type: String, _ body: String, status: Int = 200) {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": type]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
