import Foundation

/// Google Drive as rust/crates/apricot-sync/src/drive.rs uses it: one private
/// state file, replaced only while it is still the version that was read, and
/// the backups the app made.
struct GoogleDrive: Sendable {
    /// One version of the state file.
    struct Stamp: Codable, Equatable, Sendable {
        var id: String
        var etag: String
        /// Newer duplicates left by two devices that connected at once.
        var superseded: [String] = []
    }

    struct Backup: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var createdTime: String
        var size: String?
    }

    private struct Page: Decodable {
        var files: [Backup]
        var nextPageToken: String?
        var incompleteSearch: Bool?
    }

    private struct Failure: Decodable {
        struct Body: Decodable { var errors: [Reason]? }
        struct Reason: Decodable { var reason: String? }
        var error: Body
    }

    static let stateName = "apricot-sync-v1.bin"
    static let sizeLimit = 64 * 1024 * 1024
    private static let api = "https://www.googleapis.com"
    private static let folderType = "application/vnd.google-apps.folder"
    private static let marker = "appProperties has { key='apricot' and value='backup-v1' }"
    private static let attempts = 4

    let http: DriveHTTP
    /// Gives an access token, a new one when the given one was refused.
    let token: @Sendable (_ rejected: String?) async throws -> String
    var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    // MARK: State file

    /// The current version without its content, or nil when there is none.
    func stamp() async throws -> Stamp? {
        let states = try await states()
        guard let file = states.first else { return nil }
        return Stamp(id: file.id, etag: try await etag(file.id), superseded: states.dropFirst().map(\.id))
    }

    func download(_ stamp: Stamp) async throws -> Data {
        let data = try await perform(Self.request("/drive/v3/files/\(try Self.valid(stamp.id))", [("alt", "media")]))
        guard try await etag(stamp.id) == stamp.etag else { throw DriveError.concurrent }
        return data
    }

    /// Replaces exactly the version that was read, or creates the first one.
    func publish(_ data: Data, replacing old: Stamp?) async throws -> Stamp {
        guard data.count <= Self.sizeLimit else { throw DriveError.damaged }
        if let old {
            var request = Self.request(
                "/upload/drive/v2/files/\(try Self.valid(old.id))", [("uploadType", "media"), ("fields", "id,etag")],
                method: "PUT", body: data, type: "application/octet-stream"
            )
            request.setValue(old.etag, forHTTPHeaderField: "If-Match")
            // Safe to repeat: once it is written, the old version no longer matches.
            let info = try Self.info(try await perform(request))
            guard info.id == old.id else { throw DriveError.concurrent }
            return Stamp(id: old.id, etag: info.etag ?? "", superseded: old.superseded)
        }
        guard try await states().isEmpty else { throw DriveError.concurrent }
        let id = try await create(Self.stateName, in: "appDataFolder", data)
        if let first = try await states().first, first.id != id {
            // Another device was faster. Its file stays, and ours is merged into it.
            _ = try? await perform(Self.request("/drive/v3/files/\(id)", method: "DELETE"))
            throw DriveError.concurrent
        }
        return Stamp(id: id, etag: try await etag(id))
    }

    // MARK: Backups

    func backups() async throws -> [Backup] {
        try await list("drive", "\(Self.marker) and mimeType = 'application/octet-stream'")
            .sorted { $0.createdTime > $1.createdTime }
    }

    func saveCopy(_ name: String, _ data: Data) async throws {
        var folder = try await list("drive", "mimeType = '\(Self.folderType)' and \(Self.marker)")
            .sorted(by: Self.oldestFirst).first?.id
        if folder == nil {
            let body = try JSONEncoder().encode(Metadata(name: "ApricotPlayer Backups", mimeType: Self.folderType))
            folder = try Self.info(try await perform(
                Self.request("/drive/v3/files", method: "POST", body: body, type: "application/json"), repeats: false
            )).id
        }
        if let folder { _ = try await create(name, in: folder, data) }
    }

    /// Only for the automatic backups listed by `backups()`.
    func trashCopy(_ backup: Backup) async throws {
        guard backup.name.hasPrefix("automatic-") else { return }
        _ = try await perform(Self.request(
            "/drive/v3/files/\(try Self.valid(backup.id))", method: "PATCH", body: Data(#"{"trashed":true}"#.utf8),
            type: "application/json"
        ))
    }

    // MARK: Requests

    private struct Metadata: Encodable {
        var name: String
        var parents: [String]?
        var mimeType = "application/octet-stream"
        var appProperties: [String: String]? = ["apricot": "backup-v1"]
    }

    private static func oldestFirst(_ first: Backup, _ second: Backup) -> Bool {
        (first.createdTime, first.id) < (second.createdTime, second.id)
    }

    /// Every copy of the state file. The oldest one counts.
    private func states() async throws -> [Backup] {
        try await list("appDataFolder", "name = '\(Self.stateName)'").sorted(by: Self.oldestFirst)
    }

    private func list(_ space: String, _ filter: String) async throws -> [Backup] {
        var files: [Backup] = []
        var page: String?
        for _ in 0..<100 {
            var query = [
                ("spaces", space), ("q", "trashed = false and \(filter)"),
                ("fields", "nextPageToken,incompleteSearch,files(id,name,createdTime,size)"), ("pageSize", "100"),
            ]
            if let page { query.append(("pageToken", page)) }
            let data = try await perform(Self.request("/drive/v3/files", query))
            guard let result = try? JSONDecoder().decode(Page.self, from: data) else { throw DriveError.damaged }
            // A partial list could hide the state file and start a second one.
            if result.incompleteSearch == true { throw DriveError.offline }
            for file in result.files { _ = try Self.valid(file.id) }
            files += result.files
            page = result.nextPageToken
            if page == nil { return files }
        }
        throw DriveError.damaged
    }

    private func etag(_ id: String) async throws -> String {
        let data = try await perform(Self.request("/drive/v2/files/\(try Self.valid(id))", [("fields", "etag")]))
        struct Tag: Decodable { var etag: String }
        guard let tag = try? JSONDecoder().decode(Tag.self, from: data).etag,
              tag.count > 2, tag.hasPrefix("\""), tag.hasSuffix("\"") else { throw DriveError.damaged }
        return tag
    }

    private func create(_ name: String, in parent: String, _ data: Data) async throws -> String {
        guard data.count <= Self.sizeLimit else { throw DriveError.damaged }
        var metadata = Metadata(name: name, parents: [parent])
        if parent == "appDataFolder" { metadata.appProperties = nil }
        let boundary = "apricot\(UUID().uuidString)"
        var body = Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8)
        body += try JSONEncoder().encode(metadata)
        body += Data("\r\n--\(boundary)\r\nContent-Type: application/octet-stream\r\n\r\n".utf8)
        body += data
        body += Data("\r\n--\(boundary)--\r\n".utf8)
        // Repeating it after a lost answer would leave a second file.
        return try Self.info(try await perform(Self.request(
            "/upload/drive/v3/files", [("uploadType", "multipart")], method: "POST", body: body,
            type: "multipart/related; boundary=\(boundary)"
        ), repeats: false)).id
    }

    private static func info(_ data: Data) throws -> (id: String, etag: String?) {
        struct Info: Decodable { var id: String; var etag: String? }
        guard let info = try? JSONDecoder().decode(Info.self, from: data) else { throw DriveError.damaged }
        return (try valid(info.id), info.etag)
    }

    private static func valid(_ id: String) throws -> String {
        let isValid = !id.isEmpty && id.utf8.count <= 256 && id.utf8.allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
                 UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "_"), UInt8(ascii: "-"): true
            default: false
            }
        }
        guard isValid else { throw DriveError.damaged }
        return id
    }

    private static func request(
        _ path: String, _ query: [(String, String)] = [], method: String = "GET", body: Data? = nil, type: String? = nil
    ) -> URLRequest {
        var parts = URLComponents(string: api)!
        parts.path = path
        if !query.isEmpty { parts.percentEncodedQuery = String(decoding: DriveHTTP.form(query), as: UTF8.self) }
        return DriveHTTP.request(parts.url!, method: method, body: body, type: type)
    }

    /// - Parameter repeats: false for a request that must not run twice.
    private func perform(_ request: URLRequest, repeats: Bool = true) async throws -> Data {
        var access = try await token(nil)
        var isRenewed = false
        var attempt = 1
        while true {
            try Task.checkCancellation()
            var signed = request
            signed.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
            var wait: Double?
            do {
                let (data, response) = try await http.send(signed)
                switch response.statusCode {
                case 200..<300:
                    guard data.count <= Self.sizeLimit else { throw DriveError.damaged }
                    return data
                case 401:
                    guard !isRenewed else { throw DriveError.signIn }
                    isRenewed = true
                    access = try await token(access)
                    continue
                case 403:
                    let failure = try? JSONDecoder().decode(Failure.self, from: data)
                    let reasons = Set((failure?.error.errors ?? []).compactMap(\.reason))
                    if !reasons.isDisjoint(with: ["storageQuotaExceeded", "quotaExceeded"]) { throw DriveError.quota }
                    guard !reasons.isDisjoint(with: ["rateLimitExceeded", "userRateLimitExceeded"]) else {
                        throw DriveError.forbidden
                    }
                // Gone since it was listed counts as a change, too.
                case 404, 409, 412: throw DriveError.concurrent
                default: break
                }
                wait = response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
            } catch DriveError.offline {
                // The connection failed. Try again below.
            }
            guard repeats, attempt < Self.attempts else { throw DriveError.offline }
            let backOff = Double(1 << (attempt - 1)) + .random(in: 0..<0.5)
            try await sleep(.seconds(min(max(wait ?? 0, backOff), 30)))
            attempt += 1
        }
    }
}
