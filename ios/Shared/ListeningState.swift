import Foundation

/// What the widgets know about playback. Titles and times only, never an address.
struct ListeningState: Codable, Equatable, Sendable {
    var title: String?
    var isPlaying = false
    var isLive = false
    var elapsed = 0.0
    var duration: Double?
    var rate = 1.0
    /// The listener wants the remaining time as it will really pass at the chosen speed.
    var countsAtRate = true
    var date = Date.now
    /// Position of the newest bookmark made for this title, for the control in Control Center.
    var bookmark: Double?

    func remaining(at now: Date) -> Double? {
        guard !isLive, let duration, duration > 0 else { return nil }
        let played = isPlaying ? max(now.timeIntervalSince(date), 0) * rate : 0
        let left = max(duration - elapsed - played, 0)
        return countsAtRate && rate > 0 ? left / rate : left
    }

    // MARK: Storage

    static func load(from directory: URL? = AppGroup.directory) -> ListeningState {
        guard let file = directory.map(file), let data = try? Data(contentsOf: file) else { return ListeningState() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? ListeningState()
    }

    func save(to directory: URL? = AppGroup.directory) throws {
        guard let directory else { return }
        // The widget also refreshes while the phone is locked.
        try JSONEncoder().encode(self).write(
            to: Self.file(in: directory), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    static let fileName = "listening.json"

    private static func file(in directory: URL) -> URL { directory.appending(path: fileName) }
}
