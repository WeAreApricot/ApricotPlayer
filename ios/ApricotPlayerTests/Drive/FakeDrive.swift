import Foundation
import Synchronization
@testable import ApricotPlayer

/// Google Drive in memory, with its real HTTP requests and version checks.
/// Nothing in these tests reaches the network.
final class FakeDrive: Sendable {
    struct File {
        var id: String
        var name: String
        var space: String
        var type: String
        var isMarked: Bool
        var version = 1
        var data: Data
        var created: Date
    }

    struct State {
        var files: [File] = []
        var count = 0
        var requests: [URLRequest] = []
        /// Answers to give before the real one, matched by method and path.
        var faults: [(match: String, status: Int, body: String, runs: Bool)] = []
        /// Runs once, right before the next write of the state file.
        var beforeWrite: (@Sendable (FakeDrive) -> Void)?
        var isOffline = false
        var isRevoked = false
        var pageSize = 100
    }

    let state = Mutex(State())

    var http: DriveHTTP { DriveHTTP { [self] in try answer($0) } }
    var sent: [URLRequest] { state.withLock { $0.requests } }
    var stateFile: File? { state.withLock { $0.files.first { $0.name == GoogleDrive.stateName } } }

    func replaceState(with data: Data) {
        state.withLock { state in
            guard let index = state.files.firstIndex(where: { $0.name == GoogleDrive.stateName }) else { return }
            state.files[index].data = data
            state.files[index].version += 1
        }
    }

    /// - Parameter runs: the server still does the work and only the answer is lost.
    func fail(_ match: String, status: Int, body: String = "{}", runs: Bool = false, times: Int = 1) {
        state.withLock { state in
            for _ in 0..<times { state.faults.append((match, status, body, runs)) }
        }
    }

    private func answer(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        let url = request.url!, method = request.httpMethod ?? "GET"
        if method == "PUT" {
            let hook = state.withLock { state in
                defer { state.beforeWrite = nil }
                return state.beforeWrite
            }
            hook?(self)
        }
        return try state.withLock { state in
            state.requests.append(request)
            if state.isOffline { throw DriveError.offline }
            func reply(_ body: String, _ status: Int = 200) -> (Data, HTTPURLResponse) {
                (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            if url.host() == "oauth2.googleapis.com" {
                return state.isRevoked ? reply(#"{"error":"invalid_grant"}"#, 400)
                    : reply(#"{"access_token":"access","refresh_token":"refresh","expires_in":3600}"#)
            }
            guard request.value(forHTTPHeaderField: "Authorization") == "Bearer access" else { return reply("{}", 401) }
            if let index = state.faults.firstIndex(where: { "\(method) \(url.path())".contains($0.match) }) {
                let fault = state.faults.remove(at: index)
                if fault.runs { _ = try Self.handle(request, method, url, &state, reply) }
                return reply(fault.body, fault.status)
            }
            return try Self.handle(request, method, url, &state, reply)
        }
    }

    private static func handle(
        _ request: URLRequest, _ method: String, _ url: URL, _ state: inout State,
        _ reply: (String, Int) -> (Data, HTTPURLResponse)
    ) throws -> (Data, HTTPURLResponse) {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        let id = url.lastPathComponent
        let index = state.files.firstIndex { $0.id == id }

        if method == "POST" {
            let file = create(request, &state)
            state.files.append(file)
            return reply(#"{"id":"\#(file.id)"}"#, 200)
        }
        if id == "files" {
            let filter = value("q") ?? ""
            let found = state.files.filter { file in
                file.space == value("spaces")
                    && (!filter.contains("name = ") || filter.contains("name = '\(file.name)'"))
                    && (!filter.contains("mimeType = ") || filter.contains("mimeType = '\(file.type)'"))
                    && (!filter.contains("appProperties has") || file.isMarked)
            }
            let start = value("pageToken").flatMap(Int.init) ?? 0
            let page = found.dropFirst(start).prefix(state.pageSize).map { file in
                #"{"id":"\#(file.id)","name":"\#(file.name)","createdTime":"\#(file.created.formatted(.iso8601))","size":"\#(file.data.count)"}"#
            }
            let next = start + state.pageSize < found.count ? #""nextPageToken":"\#(start + state.pageSize)","# : ""
            return reply("{\(next)\"files\":[\(page.joined(separator: ","))]}", 200)
        }
        guard let index else { return reply("{}", 404) }
        switch method {
        case "PUT":
            guard request.value(forHTTPHeaderField: "If-Match") == "\"\(state.files[index].version)\"" else {
                return reply("{}", 412)
            }
            state.files[index].data = request.httpBody ?? Data()
            state.files[index].version += 1
            return reply(#"{"id":"\#(id)","etag":"\"\#(state.files[index].version)\""}"#, 200)
        case "PATCH", "DELETE":
            state.files.remove(at: index)
            return reply("{}", 200)
        default:
            if value("alt") == "media" { return (state.files[index].data, reply("", 200).1) }
            return reply(#"{"etag":"\"\#(state.files[index].version)\""}"#, 200)
        }
    }

    private static func create(_ request: URLRequest, _ state: inout State) -> File {
        struct Metadata: Decodable { var name: String; var parents: [String]?; var mimeType: String; var appProperties: [String: String]? }
        let body = request.httpBody ?? Data()
        var json = body, data = Data()
        if let type = request.value(forHTTPHeaderField: "Content-Type"), let mark = type.firstRange(of: "boundary=") {
            let boundary = Data("\r\n--\(type[mark.upperBound...])".utf8), blank = Data("\r\n\r\n".utf8)
            let first = body.range(of: blank)!.upperBound
            let middle = body.range(of: boundary, in: first..<body.endIndex)!
            json = body[first..<middle.lowerBound]
            let second = body.range(of: blank, in: middle.upperBound..<body.endIndex)!.upperBound
            data = body[second..<body.range(of: boundary, options: .backwards)!.lowerBound]
        }
        let metadata = try! JSONDecoder().decode(Metadata.self, from: json)
        state.count += 1
        return File(
            id: "file-\(state.count)", name: metadata.name,
            space: metadata.parents == ["appDataFolder"] ? "appDataFolder" : "drive", type: metadata.mimeType,
            isMarked: metadata.appProperties?["apricot"] == "backup-v1", data: Data(data),
            created: Date(timeIntervalSince1970: 1_700_000_000 + Double(state.count))
        )
    }
}
