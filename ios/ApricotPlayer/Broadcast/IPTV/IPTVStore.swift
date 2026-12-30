import Foundation
import Observation

/// The sources of IPTV and the way from a saved reference to a stream.
@MainActor @Observable
final class IPTVStore {
    static let shared = IPTVStore()

    private(set) var sources: [IPTVSource] = []
    var message: String?

    @ObservationIgnored private let file: StoredFile<[IPTVSource]>
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let vault: IPTVVault
    @ObservationIgnored private let client: IPTVClient
    @ObservationIgnored private var sessions: [String: IPTVSession] = [:]
    @ObservationIgnored private var prepared: [String: (url: URL, date: Date)] = [:]
    @ObservationIgnored private var canSave = true

    init(directory: URL = .broadcastDirectory, secrets: any SecretStore = KeychainSecretStore(), client: IPTVClient = IPTVClient()) {
        file = StoredFile(url: directory.appending(path: "iptv.json"))
        self.secrets = secrets
        self.client = client
        vault = IPTVVault(directory: directory, secrets: secrets)
        switch file.load() {
        case .missing: break
        case .value(let value):
            sources = value
            vault.removeAll(except: Set(value.map(\.id)))
        case .damaged: message = String(localized: "Seznam virov IPTV je bil poškodovan. Ohranjen je v ločeni datoteki. Vire dodaj znova.")
        case .unavailable:
            canSave = false
            message = String(localized: "Virov IPTV trenutno ni mogoče prebrati. Spremembe ne bodo shranjene.")
        }
    }

    // MARK: Sources

    func session(for source: IPTVSource) -> IPTVSession {
        if let session = sessions[source.id], session.source == source { return session }
        sessions[source.id]?.close()
        let session = IPTVSession(source: source, client: client, vault: vault) { [weak self] in
            guard let self else { throw IPTVError.sourceGone }
            return try self.secret(of: source.id)
        }
        sessions[source.id] = session
        return session
    }

    func draft(of source: IPTVSource?) throws -> IPTVDraft {
        guard let source else { return IPTVDraft() }
        // A login that cannot be unlocked is typed again.
        let secret: IPTVSecret
        do {
            secret = try self.secret(of: source.id)
        } catch IPTVError.credentialsLocked {
            secret = IPTVSecret()
        }
        return IPTVDraft(name: source.name, kind: source.kind, secret: secret)
    }

    func save(_ draft: IPTVDraft, replacing old: IPTVSource?) throws {
        guard canSave else { throw IPTVError.cannotSave }
        let (name, kind, secret) = try draft.checked()
        let source = IPTVSource(id: old?.id ?? UUID().uuidString.lowercased(), name: name, kind: kind)
        let key = Self.secretKey(source.id)
        let previous: Data?
        do {
            previous = try secrets.read(key)
            try secrets.write(JSONEncoder().encode(secret), for: key)
        } catch {
            throw IPTVError.cannotSave
        }
        var next = sources
        if let index = next.firstIndex(where: { $0.id == source.id }) { next[index] = source } else { next.append(source) }
        do {
            try file.save(next)
        } catch {
            if let previous { try? secrets.write(previous, for: key) } else { try? secrets.remove(key) }
            throw IPTVError.cannotSave
        }
        sources = next
        let isSameContent = old?.kind == kind && previous.flatMap { try? JSONDecoder().decode(IPTVSecret.self, from: $0) } == secret
        if !isSameContent {
            forget(source.id)
        }
    }

    func remove(_ source: IPTVSource) throws {
        guard canSave else { throw IPTVError.cannotSave }
        let next = sources.filter { $0.id != source.id }
        do {
            try secrets.remove(Self.secretKey(source.id))
            try file.save(next)
        } catch {
            throw IPTVError.cannotSave
        }
        sources = next
        forget(source.id)
    }

    /// Deletes the opened and saved content of a source.
    private func forget(_ id: String) {
        sessions.removeValue(forKey: id)?.close()
        prepared = prepared.filter { !$0.key.hasPrefix("\(BroadcastReference.scheme)://\(id)/") }
        try? vault.remove(id)
    }

    private func secret(of id: String) throws -> IPTVSecret {
        guard sources.contains(where: { $0.id == id }) else { throw IPTVError.sourceGone }
        guard let data = try? secrets.read(Self.secretKey(id)), let secret = try? JSONDecoder().decode(IPTVSecret.self, from: data) else {
            throw IPTVError.credentialsLocked
        }
        return secret
    }

    private static func secretKey(_ id: String) -> String { "iptv.\(id)" }

    // MARK: Playing

    /// The stream of a reference, read from this iPhone without the network.
    func stream(for reference: URL) throws -> URL {
        if let link = prepared[reference.absoluteString], link.date.timeIntervalSinceNow > -600 { return link.url }
        switch BroadcastReference(reference) {
        case .provider(let id, let kind, let item, let fileExtension):
            let secret = try secret(of: id)
            let type = fileExtension.isEmpty ? (secret.prefersHLS ? "m3u8" : "ts") : fileExtension
            guard let url = XtreamAddress(secret)?.stream(kind, id: item, fileExtension: type) else { throw IPTVError.channelGone }
            return url
        case .item(let id, let digest):
            guard let source = sources.first(where: { $0.id == id }) else { throw IPTVError.sourceGone }
            guard let link = link(source: id, digest: digest) else { throw IPTVError.channelGone }
            guard let url = source.kind == .stalker ? StalkerPortal.address(in: link) : URL.web(link) else {
                throw source.kind == .stalker ? IPTVError.noPlaybackLink : IPTVError.unsupportedStream
            }
            return url
        case .station, nil:
            throw IPTVError.channelGone
        }
    }

    /// The same, but a portal is first asked for a fresh link.
    func prepare(_ reference: URL) async throws -> URL {
        guard case .item(let id, let digest) = BroadcastReference(reference), sources.first(where: { $0.id == id })?.kind == .stalker else {
            return try stream(for: reference)
        }
        guard let command = link(source: id, digest: digest) else { throw IPTVError.channelGone }
        let url = try await StalkerPortal(secret: secret(of: id), client: client).link(for: command)
        prepared[reference.absoluteString] = (url, .now)
        return url
    }

    private func link(source: String, digest: String) -> String? {
        if let link = vault.link(source: source, digest: digest) { return link }
        // The catalog is open, but saving it has not finished or failed.
        return sessions[source]?.channels.first { BroadcastReference.digest($0.id) == digest }?.link
    }
}
