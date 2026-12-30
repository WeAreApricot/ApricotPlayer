import Foundation
import Synchronization
@testable import ApricotPlayer

/// Answers requests from the test and remembers them.
final class FakeServer: Sendable {
    private let requests = Mutex<[URLRequest]>([])
    private let answer: @Sendable (URLRequest) throws -> String

    init(_ answer: @escaping @Sendable (URLRequest) throws -> String) {
        self.answer = answer
    }

    var http: BroadcastHTTP {
        BroadcastHTTP { [self] request, _, rule in
            // The live loader refuses such a request before it is sent.
            guard let url = request.url, rule.permits(url) else { throw HTTPFailure.insecure }
            requests.withLock { $0.append(request) }
            return Data(try answer(request).utf8)
        }
    }

    var sent: [URLRequest] { requests.withLock { $0 } }
}

extension URLRequest {
    func value(of name: String) -> String? {
        url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: true) }?.queryItems?.first { $0.name == name }?.value
    }
}
