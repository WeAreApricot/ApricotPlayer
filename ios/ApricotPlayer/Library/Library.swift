import SwiftUI

@MainActor @Observable final class Library {
    struct Snapshot: Codable, Sendable {
        var tracks: [Track] = [], favorites: [Track] = [], later: [Track] = [], history: [Track] = []
        var bookmarks: [Bookmark] = []
        var playlists: [Playlist] = []
        var positions: [String: Double] = [:]
        var last: Track?
        var counts: [String: Int] = [:]
        var listening: ListeningDates?
    }

    var tracks: [Track] = [] { didSet { scheduleSave() } }
    var favorites: [Track] = [] { didSet { scheduleSave() } }
    var history: [Track] = [] { didSet { scheduleSave() } }
    var later: [Track] = [] { didSet { scheduleSave() } }
    var positions: [String: Double] = [:] { didSet { scheduleSave() } }
    var playlists: [Playlist] = [] { didSet { scheduleSave() } }
    var bookmarks: [Bookmark] = [] { didSet { scheduleSave() } }
    var last: Track? { didSet { scheduleSave() } }
    private(set) var counts: [String: Int] = [:] { didSet { scheduleSave() } }
    private(set) var listening = ListeningDates()
    var message: String?
    var keepsHistory: Bool {
        didSet { UserDefaults.standard.set(keepsHistory, forKey: "saveHistory") }
    }
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var canWrite = true
    @ObservationIgnored private var pending: Task<Void, Never>?

    init(file: URL = URL.applicationSupportDirectory.appending(path: "library-v1.json")) {
        self.file = file
        keepsHistory = UserDefaults.standard.object(forKey: "saveHistory") as? Bool ?? true
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            let value = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: file))
            tracks = value.tracks
            favorites = value.favorites
            history = value.history
            later = value.later
            positions = value.positions
            playlists = value.playlists
            bookmarks = value.bookmarks
            last = value.last
            counts = value.counts
            listening = value.listening ?? ListeningDates()
        } catch {
            canWrite = false
            message = String(localized: "Knjižnice ni mogoče prebrati. Shranjevanje je ustavljeno, da se podatki ne prepišejo.")
        }
    }

    private func scheduleSave() {
        guard canWrite, pending == nil else { return }
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            self?.flush()
        }
    }

    func flush() {
        guard canWrite else { return }
        do { try saveNow() }
        catch { message = String(localized: "Knjižnice ni mogoče shraniti. Preveri prostor na napravi.") }
    }

    /// Sync must stop before updating its baseline if this snapshot cannot be saved.
    func saveNow() throws {
        guard canWrite else { throw SyncError.localStorage }
        pending?.cancel()
        pending = nil
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch { throw SyncError.localStorage }
    }

    private var snapshot: Snapshot {
        Snapshot(tracks: tracks, favorites: favorites, later: later, history: history, bookmarks: bookmarks,
                 playlists: playlists, positions: positions, last: last, counts: counts, listening: listening)
    }

    /// Everything saved here. Throws when the file could not be read, so a backup is never silently empty.
    func contents() throws -> Snapshot {
        guard canWrite else { throw SyncError.localStorage }
        return snapshot
    }

    func replace(with value: Snapshot) throws {
        guard canWrite else { throw SyncError.localStorage }
        tracks = value.tracks
        favorites = value.favorites
        later = value.later
        history = value.history
        bookmarks = value.bookmarks
        playlists = value.playlists
        positions = value.positions
        last = value.last
        counts = value.counts
        listening = value.listening ?? ListeningDates()
        try saveNow()
    }

    /// Also works when the file could not be read, because the user asked to delete it.
    func erase() throws {
        canWrite = true
        keepsHistory = true
        try replace(with: Snapshot())
    }

    var allTracks: [Track] {
        var seen = Set<String>()
        let groups = [tracks, favorites, later, history, playlists.flatMap(\.tracks), bookmarks.map(\.track)]
        return groups.joined().filter { seen.insert($0.id).inserted }
    }

    func add(_ track: Track) { add([track]) }
    func add(_ items: [Track]) {
        var known = Set(tracks.map(\.id))
        tracks.insert(contentsOf: items.filter { known.insert($0.id).inserted }, at: 0)
    }

    func record(_ track: Track) {
        guard keepsHistory, track.kind != .iptv else { return }
        last = track
        listening.play(track.id, at: .now)
        history.removeAll { $0.id == track.id }
        history.insert(track, at: 0)
        if history.count > 500 { history.removeLast(history.count - 500) }
        counts[track.id, default: 0] += 1
    }

    func clearHistory() {
        counts = [:]
        listening = ListeningDates()
        history = []
        last = nil
    }

    func bookmark(_ track: Track, at seconds: Double) {
        guard seconds.isFinite, seconds >= 0, !track.isLive else { return }
        bookmarks.insert(Bookmark(track: track, seconds: seconds, name: track.title), at: 0)
        announce(String(localized: "Zaznamek dodan"), short: String(localized: "Zaznamek"))
    }

    func toggleFavorite(_ track: Track) {
        if favorites.contains(where: { $0.id == track.id }) {
            favorites.removeAll { $0.id == track.id }
            announce(String(localized: "Odstranjeno iz priljubljenih"), short: String(localized: "Odstranjeno"))
        } else {
            favorites.insert(track, at: 0)
            announce(String(localized: "Dodano med priljubljene"), short: String(localized: "Dodano"))
        }
    }

    func toggleLater(_ track: Track) {
        if later.contains(where: { $0.id == track.id }) {
            later.removeAll { $0.id == track.id }
            announce(String(localized: "Odstranjeno s seznama za pozneje"), short: String(localized: "Odstranjeno"))
        } else {
            later.insert(track, at: 0)
            announce(String(localized: "Shranjeno za pozneje"), short: String(localized: "Shranjeno"))
        }
    }

    /// `short` is said instead when the listener chose short announcements.
    func announce(_ text: String, short: String? = nil) {
        Announcer.post(text, short: short)
    }

    func resolvedURL(for track: Track) -> URL {
        if IPTVResolver.handles(track) { return IPTVResolver.resolve(track) ?? track.url }
        if let offline = Downloads.shared.localURL(for: track) { return offline }
        if let part = VaultPart(track), let file = VaultFiles().file(of: part) { return file }
        guard track.url.isFileURL else { return track.requestURL }
        return Self.remap(track.url)
    }

    static func remap(_ url: URL) -> URL {
        let parts = url.standardizedFileURL.pathComponents
        guard let index = parts.firstIndex(of: "Documents"), index > 0 else { return url }
        return parts.dropFirst(index + 1).reduce(URL.documentsDirectory) { $0.appending(component: $1) }
    }
}
