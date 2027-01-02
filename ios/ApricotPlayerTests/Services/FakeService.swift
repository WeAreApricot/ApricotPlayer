import Foundation
import Synchronization
@testable import ApricotPlayer

/// Answers requests from a list and remembers them.
final class FakeService: Sendable {
    struct Answer: Sendable {
        var status = 200
        var body = ""
        var headers: [String: String]?
    }

    /// Runs before the answer to a request whose address contains the text.
    let before = Mutex<(path: String, work: @Sendable @MainActor () async -> Void)?>(nil)

    private let state = Mutex<(answers: [(String, Answer)], requests: [URLRequest])>(([], []))

    var requests: [URLRequest] { state.withLock { $0.requests } }

    /// The next request whose address contains this text gets this answer.
    func answer(_ path: String, _ body: String = "", status: Int = 200, headers: [String: String]? = nil) {
        state.withLock { $0.answers.append((path, Answer(status: status, body: body, headers: headers))) }
    }

    var http: ServiceHTTP {
        ServiceHTTP { request in
            let address = request.url?.absoluteString ?? ""
            let work = self.before.withLock { before in
                guard let found = before, address.contains(found.path) else { return nil as (@Sendable @MainActor () async -> Void)? }
                before = nil
                return found.work
            }
            await work?()
            let answer = self.state.withLock { state -> Answer? in
                state.requests.append(request)
                guard let index = state.answers.firstIndex(where: { address.contains($0.0) }) else { return nil }
                return state.answers.remove(at: index).1
            }
            guard let answer, let url = request.url,
                  let response = HTTPURLResponse(url: url, statusCode: answer.status, httpVersion: nil, headerFields: answer.headers)
            else { throw ServiceError.offline }
            return (Data(answer.body.utf8), response)
        }
    }

    func text(of request: URLRequest?) -> String { String(decoding: request?.httpBody ?? Data(), as: UTF8.self) }

    static let provider = ServiceProvider.spotify(clientID: String(repeating: "a", count: 32))!

    /// An account with a saved refresh token.
    @MainActor func account(secrets: MemorySecretStore = .init()) -> ServiceAccount {
        try? secrets.write(Data("refresh1".utf8), for: Self.provider.secret)
        return ServiceAccount(provider: Self.provider, http: http, secrets: secrets)
    }
}
