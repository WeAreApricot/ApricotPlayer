import Foundation
import Observation

/// The opened content of one source. A failed refresh keeps the last good
/// channels and guide.
@MainActor @Observable
final class IPTVSession: Identifiable {
    let source: IPTVSource
    private(set) var channels: [IPTVChannel] = []
    private(set) var guide = ProgrammeGuide()
    private(set) var phase = LoadPhase.idle
    private(set) var guideMessage: String?
    /// Grows when the channels change, so screens know to read them again.
    private(set) var revision = 0
    /// The time programmes are shown for.
    private(set) var now = Date.now

    /// The channels of a list have a login in HTTP links and nobody answered yet.
    var needsHTTPAnswer = false

    @ObservationIgnored private let client: IPTVClient
    @ObservationIgnored private let vault: IPTVVault
    @ObservationIgnored private let secret: @MainActor () throws -> IPTVSecret
    @ObservationIgnored private var loadedAt: Date?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private(set) var isClosed = false

    init(source: IPTVSource, client: IPTVClient, vault: IPTVVault, secret: @escaping @MainActor () throws -> IPTVSecret) {
        self.source = source
        self.client = client
        self.vault = vault
        self.secret = secret
    }

    var isRefreshing: Bool { phase == .loading }

    /// Shows the saved catalog at once and reads an older one again quietly.
    func open() async {
        await openSaved()
        now = .now
        let isFresh = loadedAt.map { now.timeIntervalSince($0) < 4 * 3600 } ?? false
        if work != nil || !isFresh { await refresh() }
    }

    /// Reads what is saved on this iPhone, without the network.
    func openSaved() async {
        if channels.isEmpty, phase == .idle {
            phase = .loading
            let catalog = await vault.catalog(of: source.id)
            let saved = await vault.guide(of: source.id)
            guard !isClosed, channels.isEmpty else { return }
            if let catalog {
                channels = catalog.channels
                loadedAt = catalog.date
                revision += 1
                checkLinks()
            }
            if let saved { guide = saved.guide }
            phase = catalog == nil ? .idle : .loaded
        }
    }

    /// Reads the channels and the guide again. Leaving the screen does not
    /// stop it, and a second call waits for the same work.
    func refresh() async {
        if let work { return await work.value }
        let task = Task { await read() }
        work = task
        await task.value
    }

    func episodes(of series: IPTVChannel) async throws -> [IPTVChannel] {
        try await client.episodes(of: series, secret())
    }

    func updateTime() {
        now = .now
    }

    /// The source was changed or removed: nothing may be saved any more.
    func close() {
        isClosed = true
        work?.cancel()
    }

    private func read() async {
        defer { work = nil }
        phase = .loading
        do {
            let secret = try secret()
            let loaded = try await client.channels(source.kind, secret)
            guard !isClosed else { return }
            if loaded != channels {
                channels = loaded
                revision += 1
            }
            loadedAt = .now
            now = .now
            phase = .loaded
            checkLinks()
            try? await vault.save(IPTVCatalog(date: .now, channels: loaded), of: source)
            guard !isClosed else { return }
            do {
                if let fresh = try await client.guide(source.kind, secret, for: loaded) {
                    guard !isClosed else { return }
                    guide = fresh
                    try? await vault.save(IPTVSavedGuide(date: .now, guide: fresh), of: source.id)
                } else {
                    guide = ProgrammeGuide()
                }
                guideMessage = nil
            } catch {
                guideMessage = String(localized: "Programskega vodnika ni bilo mogoče naložiti: \(IPTVError.text(error))")
            }
        } catch {
            guard !isClosed else { return }
            phase = .failed(IPTVError.text(error))
        }
    }

    /// Lists use one kind of links, so the first few hundred tell enough.
    private func checkLinks() {
        guard source.kind == .playlist, let secret = try? secret(), !secret.isHTTPAnswered else { return }
        needsHTTPAnswer = channels.prefix(300).contains { channel in
            PlaylistLink(channel.link).map { $0.url.isWebAddress && !secret.rule(for: $0.url).permits($0.url) } ?? false
        }
    }
}
