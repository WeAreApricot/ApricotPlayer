import Foundation

/// The stores a backup is made from and restored into.
@MainActor
struct PhoneStores {
    let library: Library
    let podcasts: PodcastStore
    let radio: RadioStore
    let smartLists: SmartListStore
    var player: Player?
    var defaults = UserDefaults.standard

    /// A store that could not be read throws, so a backup never silently leaves something out.
    func read() async throws -> PhoneContents {
        try await PhoneContents(
            library: library.contents(), podcasts: podcasts.contents(), radio: radio.contents(),
            smartLists: smartLists.contents(), settings: BackupSettings(from: defaults)
        )
    }

    /// Replaces the contents of all stores. After an error some of them can already be changed.
    func write(_ contents: PhoneContents) async throws {
        // Playback would write its position into the new library.
        player?.stop()
        try library.replace(with: contents.library)
        try await podcasts.replace(with: contents.podcasts)
        try radio.replace(with: contents.radio)
        try smartLists.replace(with: contents.smartLists)
        contents.settings.write(to: defaults)
        reloadSettings()
    }

    /// Settings that live objects read only once.
    func reloadSettings() {
        library.keepsHistory = defaults.object(forKey: "saveHistory") as? Bool ?? true
        guard let player else { return }
        player.preferences = .load(from: defaults)
        player.sound.value = .load(from: defaults)
        player.quickPositions.reload()
        player.prepareIdle()
    }
}

extension PhoneStores {
    init(session: AppSession) {
        self.init(library: session.library, podcasts: .shared, radio: .shared, smartLists: .shared, player: session.player)
    }
}
