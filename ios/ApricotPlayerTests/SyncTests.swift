import Foundation
import Testing
@testable import ApricotPlayer

struct SyncTests {
    private func track(_ name: String, kind: Track.Kind = .direct) throws -> Track {
        Track(title: name, url: try #require(URL(string: "https://media.example.com/\(name).mp3")), kind: kind)
    }

    private func address(_ name: String) -> String { "https://media.example.com/\(name).mp3" }

    private func desktop(_ files: [SyncCategory: String]) throws -> DesktopData {
        try DesktopData(files: files.mapValues { Data($0.utf8) })
    }

    private func row(_ name: String) -> String {
        #"{"title":"\#(name)","channel":"","kind":"audio","url":"\#(address(name))","custom":7}"#
    }

    private func withFolder(_ body: (URL, SyncEngine) async throws -> Void) async throws {
        let root = URL.temporaryDirectory.appending(path: "sync-\(UUID())", directoryHint: .isDirectory)
        let folder = root.appending(path: "ApricotPlayer", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let engine = SyncEngine(store: SyncStore(directory: root.appending(path: "store")))
        _ = try await engine.remember(folder: folder)
        try await body(folder, engine)
    }

    /// The same steps as SyncModel, without the library.
    private func sync(
        _ phone: PhoneData, _ engine: SyncEngine, _ decision: SyncDecision = SyncDecision()
    ) async throws -> PhoneData {
        let preview = try await engine.preview(phone: phone)
        let written = try await engine.write(preview, decision: decision, phone: phone)
        var phone = phone
        phone.apply(written.changes, source: preview.plan.computer.tracks, hiding: preview.blocked)
        _ = try await engine.finish(preview, decision: decision, written: written, late: [])
        return phone
    }

    private func rows(_ folder: URL, _ category: SyncCategory) throws -> [JSONValue] {
        let data = try Data(contentsOf: folder.appending(path: category.fileName))
        return try #require(JSONDecoder().decode(JSONValue.self, from: data).items)
    }

    @Test("Private and unsupported addresses are never shared", arguments: [
        "http://tv.example.com/live/user/pass/1.ts", "http://tv.example.com/iptv/live/user/pass/1.ts",
        "http://tv.example.com/user/pass/123.ts", "http://tv.example.com/get.php",
        "http://user:pass@tv.example.com/a", "https://example.com/a?token=x", "http://192.168.1.4/a",
        "http://nas.local/a", "http://localhost/a", "file:///a.mp3", "https://www.youtube.com/watch",
        "https://open.spotify.com/track/1", "apricot-iptv://saved/a/b",
    ])
    func privateAddresses(address: String) {
        #expect(SyncAddress.portable(address) == nil)
    }

    @Test func publicAddressesHaveOneSpelling() {
        #expect(SyncAddress.portable("HTTPS://Example.com:443") == "https://example.com/")
    }

    @Test func iptvNeverReachesTheComputer() throws {
        let channel = try track("channel", kind: .iptv)
        var phone = PhoneData()
        phone.favorites = [channel]
        phone.history = [try track("channel")]
        phone.positions = [channel.id: 50]
        phone.playlists = [PhonePlaylist(id: UUID(), name: "Mix", tracks: [channel])]
        phone.bookmarks = [PhoneBookmark(id: UUID(), track: channel, seconds: 5, name: "A")]
        let preview = SyncPreview(
            phone: phone, desktop: DesktopData(), contents: .init(), folder: .temporaryDirectory, base: nil
        )
        #expect(preview.plan.changes(choices: [:], deleting: true).isEmpty)
    }

    @Test func firstSyncAddsToBothSidesAndKeepsUnknownContent() async throws {
        try await withFolder { folder, engine in
            let private1 = #"{"title":"TV","kind":"live","url":"apricot-iptv://saved/a/b","apricot_private_address":true}"#
            try Data("[\(row("pc")),\(private1)]".utf8).write(to: folder.appending(path: "favorites.json"))
            let settings = Data(#"{"language":"sl"}"#.utf8)
            try settings.write(to: folder.appending(path: "settings.json"))
            var phone = PhoneData()
            phone.favorites = [try track("phone")]

            phone = try await sync(phone, engine)

            #expect(phone.favorites.map(\.title) == ["phone", "pc"])
            let saved = try rows(folder, .favorites)
            #expect(saved.map { $0["title"]?.text } == ["phone", "pc", "TV"])
            #expect(saved[1]["custom"] == .integer(7))
            #expect(try Data(contentsOf: folder.appending(path: "settings.json")) == settings)
            let again = try await engine.preview(phone: phone)
            #expect(again.plan.changes(choices: [:], deleting: true).isEmpty)
            #expect(again.plan.conflicts.isEmpty)
        }
    }

    @Test func deletionsWaitForPermissionAndThenPropagate() async throws {
        try await withFolder { folder, engine in
            var phone = PhoneData()
            phone.favorites = [try track("a"), try track("b")]
            phone = try await sync(phone, engine)
            phone.favorites.removeFirst()

            phone = try await sync(phone, engine)
            #expect(try rows(folder, .favorites).count == 2)
            #expect(phone.favorites.count == 1)

            phone = try await sync(phone, engine, SyncDecision(deleting: true))
            #expect(try rows(folder, .favorites).map { $0["title"]?.text } == ["b"])
        }
    }

    @Test func folderKeepsPrivateEpisodesAndRemembersPodcasts() async throws {
        try await withFolder { folder, engine in
            var open = PodcastFeed(url: try #require(URL(string: "https://example.org/open")))
            var closed = PodcastFeed(url: try #require(URL(string: "https://example.org/closed")))
            closed.hasLogin = true
            open.episodes = [PodcastEpisode(id: "podcast:\(open.id)#1", title: "A", mediaURL: URL(string: address("a")))]
            closed.episodes = [PodcastEpisode(id: "podcast:\(closed.id)#1", title: "B", mediaURL: URL(string: address("b"))),
                               PodcastEpisode(id: "podcast:\(closed.id)#2", title: "D", mediaURL: URL(string: address("d")))]
            let public1 = try #require(open.track(for: open.episodes[0]))
            let private1 = try #require(closed.track(for: closed.episodes[0]))
            let unheard = try #require(closed.track(for: closed.episodes[1]))
            let file = folder.appending(path: SyncCategory.positions.fileName)
            // Shared by the computer before. It stays as it is.
            try Data(#"{"\#(address("b"))":7}"#.utf8).write(to: file)
            var phone = PhoneData()
            phone.tracks = [public1, private1, unheard]
            phone.feeds = [open.id: false, closed.id: true]
            // Only the position of the public episode is left once its podcast is gone.
            phone.favorites = [private1, unheard, try track("c")]
            phone.positions = [public1.id: 100, private1.id: 200]
            phone = try await sync(phone, engine)
            phone.tracks = []
            phone.feeds = [:]
            phone = try await sync(phone, engine, SyncDecision(deleting: true))

            #expect(try rows(folder, .favorites).map { $0["title"]?.text } == ["c"])
            let saved = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: file))
            #expect(saved[address("a")]?.seconds == 100)
            #expect(saved[address("b")]?.seconds == 7)
            #expect(phone.positions == [public1.id: 100, private1.id: 200])
        }
    }

    @Test func missingPairMarkerNeverPropagatesDeletions() async throws {
        try await withFolder { folder, engine in
            var phone = PhoneData()
            phone.favorites = [try track("a")]
            phone = try await sync(phone, engine)
            try FileManager.default.removeItem(at: folder.appending(path: SyncFolder.markerName))
            try Data("[]".utf8).write(to: folder.appending(path: "favorites.json"))
            #expect(try await engine.preview(phone: phone).plan.deletions.isEmpty)
        }
    }

    @Test func missingFileIsNotAListOfDeletions() async throws {
        try await withFolder { folder, engine in
            var phone = PhoneData()
            phone.favorites = [try track("a")]
            phone = try await sync(phone, engine)
            try FileManager.default.removeItem(at: folder.appending(path: "favorites.json"))
            #expect(try await engine.preview(phone: phone).plan.deletions.isEmpty)
        }
    }

    @Test func positionConflictStaysUntilDecidedAndAllowsGoingBack() async throws {
        try await withFolder { folder, engine in
            let file = folder.appending(path: "playback_positions.json")
            var phone = PhoneData()
            phone.tracks = [Track(
                title: "A", url: try #require(URL(string: address("a"))), kind: .episode, id: "guid"
            )]
            phone.positions = ["guid": 100]
            phone = try await sync(phone, engine)
            phone.positions = ["guid": 40]
            try Data(#"{"\#(address("a"))":"300","C:\\a.mp3":9}"#.utf8).write(to: file)

            phone = try await sync(phone, engine)
            #expect(phone.positions == ["guid": 40])
            let conflict = try #require(try await engine.preview(phone: phone).plan.conflicts.first)

            phone = try await sync(phone, engine, SyncDecision(choices: [conflict.id: .phone]))
            let saved = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: file))
            #expect(saved[address("a")]?.seconds == 40)
            #expect(saved["C:\\a.mp3"]?.seconds == 9)
        }
    }

    @Test func playlistMergeKeepsRepeatedEntries() {
        let conflict = SyncConflict(id: SyncKey(category: .playlists, key: "Mix"), title: "Mix",
                                    phone: .playlist(["a", "a"]), computer: .playlist(["a", "b"]))
        #expect(conflict.joined == .playlist(["a", "b", "a"]))
    }

    @MainActor @Test(arguments: ["http", "https"])
    func subscribedEpisodeUsesImportedPositionBeforeFirstPlay(scheme: String) throws {
        let key = "\(scheme)://media.example.com/a.mp3"
        let file = URL.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let library = Library(file: file)
        var feed = PodcastFeed(url: try #require(URL(string: "https://example.org/rss")))
        let episode = PodcastEpisode(id: "podcast:feed#guid", title: "A", mediaURL: URL(string: key))
        feed.episodes = [episode]
        let track = try #require(feed.track(for: episode))
        #expect(track.url.absoluteString == key)
        #expect(track.requestURL.absoluteString == address("a"))
        #expect(try DownloadPolicy.medium(for: track) == .file)
        var phone = PhoneData(library: library, feeds: [feed])
        phone.apply([SyncChange(target: .phone, category: .positions, key: key, title: "A",
                                old: nil, new: .position(100))], source: [:], hiding: [])
        #expect(phone.positions[episode.id] == 100)
        phone.positions[key] = 100
        phone.positions[episode.id] = 40
        #expect(phone.snapshot(hiding: []).records[.positions]?[key] == .position(40))
    }

    @Test func playlistKeepsEntriesThePhoneCannotSee() throws {
        let video = #"{"title":"V","kind":"youtube","url":"https://www.youtube.com/watch?v=1"}"#
        var data = try desktop([.playlists: #"[{"title":"Mix","note":"x","items":[\#(row("a")),\#(video),\#(row("b"))]}]"#])
        let old = data.snapshot(hiding: [])
        for value in [SyncValue.playlist([address("b"), address("a")]), nil] {
            let change = SyncChange(
                target: .computer, category: .playlists, key: "Mix", title: "Mix",
                old: old.records[.playlists]?["Mix"], new: value
            )
            #expect(data.apply([change], source: [:], hiding: [], now: .now) == [.playlists])
            let playlist = try #require(data.documents[.playlists]?.items?.first)
            #expect(playlist["note"] == .string("x"))
            let titles = playlist["items"]?.items?.compactMap { $0["title"]?.text }
            #expect(titles == (value == nil ? ["V"] : ["b", "a", "V"]))
        }
    }

    @Test func bookmarkFromTheDesktopKeepsItsIdentityAndExcerpt() async throws {
        try await withFolder { folder, engine in
            let source = #"[{"id":"1735-1234","name":"Old","position":10,"end_position":20,"media":\#(row("a"))}]"#
            try Data(source.utf8).write(to: folder.appending(path: "bookmarks.json"))
            var phone = try await sync(PhoneData(), engine)
            #expect(phone.bookmarks.count == 1)
            phone.bookmarks[0].name = "New"
            phone = try await sync(phone, engine)
            let saved = try rows(folder, .bookmarks)
            #expect(saved.count == 1)
            #expect(saved[0]["id"] == .string("1735-1234"))
            #expect(saved[0]["name"] == .string("New"))
            #expect(saved[0]["end_position"]?.seconds == 20)
        }
    }

    @Test func listenLaterKeepsTheNewestInItsPlaceOnBothSides() async throws {
        try await withFolder { folder, engine in
            var phone = PhoneData()
            phone.later = [try track("new"), try track("old")]
            phone = try await sync(phone, engine)
            #expect(try rows(folder, .later).map { $0["title"]?.text } == ["old", "new"])
            let phone2 = PhoneData()
            let desktop = try DesktopData(files: [.later: Data(contentsOf: folder.appending(path: "listen-later.json"))])
            let preview = SyncPreview(phone: phone2, desktop: desktop, contents: .init(), folder: nil, base: nil)
            var imported = phone2
            imported.apply(
                preview.plan.changes(choices: [:], deleting: false),
                source: preview.plan.computer.tracks, hiding: preview.blocked
            )
            #expect(imported.later.map(\.title) == ["new", "old"])
        }
    }

    @Test func disabledHistoryIsNotSynced() throws {
        var phone = PhoneData()
        phone.keepsHistory = false
        let preview = SyncPreview(
            phone: phone, desktop: try desktop([.history: "[\(row("a"))]"]),
            contents: .init(), folder: .temporaryDirectory, base: nil
        )
        #expect(preview.plan.changes(choices: [:], deleting: true).isEmpty)
    }

    @Test func damagedOrChangedFilesStopTheSync() async throws {
        try await withFolder { folder, engine in
            let file = folder.appending(path: "favorites.json")
            try Data("[".utf8).write(to: file)
            await #expect(throws: SyncError.damaged("favorites.json")) {
                try await engine.preview(phone: PhoneData())
            }
            try Data("[]".utf8).write(to: file)
            var phone = PhoneData()
            phone.favorites = [try track("a")]
            let preview = try await engine.preview(phone: phone)
            let newer = Data("[\(row("b"))]".utf8)
            try newer.write(to: file)
            await #expect(throws: SyncError.changed) {
                try await engine.write(preview, decision: SyncDecision(), phone: phone)
            }
            #expect(try Data(contentsOf: file) == newer)
        }
    }

    @Test func playbackDuringThePreviewIsNotOverwritten() async throws {
        try await withFolder { _, engine in
            var phone = PhoneData()
            phone.positions = [address("a"): 10, address("b"): 10]
            let preview = try await engine.preview(phone: phone)
            phone.positions[address("a")] = 60
            let written = try await engine.write(preview, decision: SyncDecision(), phone: phone)
            #expect(written.changes.map(\.key) == [address("b")])
        }
    }

    @Test func undoRestoresBothSides() async throws {
        try await withFolder { folder, engine in
            let original = Data("[\(row("pc"))]".utf8)
            let file = folder.appending(path: "favorites.json")
            try original.write(to: file)
            var phone = PhoneData()
            phone.favorites = [try track("phone")]
            let after = try await sync(phone, engine)
            let result = try await engine.undo(phone: after)
            #expect(result.phone == phone)
            #expect(result.restoredFiles)
            #expect(try Data(contentsOf: file) == original)
        }
    }

    @Test func undoLeavesNewerComputerFiles() async throws {
        try await withFolder { folder, engine in
            var phone = PhoneData()
            phone.favorites = [try track("phone")]
            let after = try await sync(phone, engine)
            let file = folder.appending(path: "favorites.json")
            try Data("[]".utf8).write(to: file)
            #expect(try await engine.undo(phone: after).restoredFiles == false)
            #expect(try Data(contentsOf: file) == Data("[]".utf8))
        }
    }

    @Test func plainArchiveOpensAndEncryptedIsRefused() throws {
        let cloud = #"{"data":{"favorites":{":1":{"changed_ms":1,"device":"d","value":\#(row("a"))},":2":{"changed_ms":1,"device":"d","value":null}}},"devices":{},"revoked":[]}"#
        let data = Data(cloud.utf8).base64EncodedString()
        let plain = try DesktopArchive.read(Data(#"{"version":1,"header":null,"data":"\#(data)"}"#.utf8), name: "a")
        #expect(plain.snapshot(hiding: []).records[.favorites] == [address("a"): .item])
        #expect(throws: SyncError.encryptedArchive) {
            try DesktopArchive.read(Data(#"{"version":1,"header":{},"data":""}"#.utf8), name: "a")
        }
        #expect(throws: SyncError.newerFormat) {
            try DesktopArchive.read(Data(#"{"version":2,"data":""}"#.utf8), name: "a")
        }
    }
}
