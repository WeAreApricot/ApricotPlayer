import CryptoKit
import Foundation
import Testing
@testable import ApricotPlayer

/// Two devices and Google Drive in memory. Merging and encryption are the
/// desktop's own code, so the other device stands for a computer as well.
struct DriveSyncTests {
    private let drive = FakeDrive()
    private static let password = "dolgo testno geslo"

    private func track(_ name: String) throws -> Track {
        Track(title: name, url: try #require(URL(string: "https://media.example.com/\(name).mp3")), kind: .direct)
    }

    private func address(_ name: String) -> String { "https://media.example.com/\(name).mp3" }

    /// Two connected devices with an equal state.
    private func pair(_ prepare: (DriveTestDevice) throws -> Void = { _ in }) async throws -> (DriveTestDevice, DriveTestDevice) {
        let first = try DriveTestDevice(drive), second = try DriveTestDevice(drive)
        try prepare(first)
        _ = try await first.connect("Računalnik")
        try await first.merge()
        #expect(try await second.connect("iPhone") == nil)
        let id = try await second.status().state.device
        try await first.sync(.approve(device: id))
        _ = try await second.engine.prepareFirst(second.current)
        try await second.merge()
        try await first.sync()
        return (first, second)
    }

    @Test func offlineChangesOnBothDevicesMerge() async throws {
        let (first, second) = try await pair { $0.phone.favorites = [try track("a")] }
        #expect(second.phone.favorites.map(\.title) == ["a"])
        first.phone.favorites.append(try track("b"))
        second.phone.favorites.append(try track("c"))
        drive.state.withLock { $0.isOffline = true }
        await #expect(throws: DriveError.offline) { try await second.sync() }
        drive.state.withLock { $0.isOffline = false }

        try await first.sync()
        try await second.sync()
        try await first.sync()
        #expect(Set(first.phone.favorites.map(\.title)) == ["a", "b", "c"])
        #expect(Set(second.phone.favorites.map(\.title)) == ["a", "b", "c"])
    }

    @Test func deletionReachesTheOtherDevice() async throws {
        let (first, second) = try await pair { $0.phone.favorites = [try track("a"), try track("b")] }
        second.phone.favorites.removeAll { $0.title == "a" }
        try await second.sync()
        try await first.sync()
        #expect(first.phone.favorites.map(\.title) == ["b"])
    }

    @Test("Going back on purpose wins over the later position", arguments: [true, false])
    func deliberateJumpBack(startsOnComputer: Bool) async throws {
        let (computer, phone) = try await pair()
        let (first, second) = startsOnComputer ? (computer, phone) : (phone, computer)
        let key = address("book")
        first.phone.positions[key] = 2400
        try await first.sync()
        try await second.sync()
        #expect(second.phone.positions[key] == 2400)

        first.phone.positions[key] = 600
        try await first.sync()
        try await second.sync()
        #expect(second.phone.positions[key] == 600)
        // And it stays there on both.
        try await second.sync()
        try await first.sync()
        #expect(first.phone.positions[key] == 600)
    }

    @Test func theLaterListenWinsEvenWhenItIsSentFirst() async throws {
        let (first, second) = try await pair()
        let key = address("book")
        second.phone.positions[key] = 100
        // Offline on the phone. The time of the change is kept with it.
        try await second.engine.capture(second.current)
        try await Task.sleep(for: .milliseconds(20))
        first.phone.positions[key] = 900
        try await first.sync()
        try await second.sync()
        #expect(second.phone.positions[key] == 900)
    }

    @Test("An old position does not beat a newer one at the first merge", arguments: [true, false])
    func firstMergeDatesPositionsByTheirPlays(timeIsKnown: Bool) async throws {
        let computer = try DriveTestDevice(drive), phone = try DriveTestDevice(drive)
        let book = address("book")
        computer.phone.positions = [book: 900]
        computer.played = [book: .now.addingTimeInterval(-86_400)]
        _ = try await computer.connect("Računalnik", secret: Self.password)
        try await computer.merge()
        let key = try #require(try await computer.engine.recoveryKey())

        phone.phone.positions = [book: 100]
        if timeIsKnown {
            let march = Date.now.addingTimeInterval(-86_400 * 90)
            phone.played = [book: march, address("other"): march]
        }
        _ = try #require(try await phone.connect("iPhone", secret: key))
        // A later capture, before the user agrees, writes the file anew.
        phone.phone.positions[address("other")] = 50
        _ = try await phone.engine.capture(phone.current)
        _ = try await phone.engine.prepareFirst(phone.current)
        try await phone.merge()
        #expect(phone.phone.positions == [book: 900, address("other"): 50])

        // From here on a change is as new as it is.
        phone.phone.positions[book] = 300
        try await phone.sync()
        try await computer.sync()
        #expect(computer.phone.positions[book] == 300)
    }

    @MainActor @Test func aRestoreKeepsProgressThatWasNotSynced() async throws {
        let device = try DriveTestDevice(drive)
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let book = address("book")
        device.phone.positions = [book: 100]
        _ = try await device.connect("iPhone")
        try await device.merge()
        let model = DriveSyncModel(
            library: fixture.library, player: fixture.player,
            configuration: DriveConfiguration(clientID: "test.apps.googleusercontent.com"),
            store: device.store, http: drive.http, secrets: device.secrets
        )
        fixture.library.positions = [book: 900]
        _ = try await model.pauseForRestore()
        // The restore fails or is undone, so the phone has its own state again.
        device.phone.positions = [book: 900]
        try await device.sync()
        #expect(device.phone.positions == [book: 900])
    }

    @Test func positionOfThePlayingItemIsLeftToTheListener() async throws {
        let (first, second) = try await pair()
        let book = try track("book")
        first.phone.tracks = [book]
        second.phone.tracks = [book]
        first.phone.positions = [book.id: 2400]
        try await first.sync()
        second.playing = book
        second.phone.positions = [book.id: 30]
        try await second.engine.capture(second.current)
        _ = try await second.engine.pass(.sync)
        second.phone.positions = [book.id: 60]
        try await second.adopt()
        #expect(second.phone.positions == [book.id: 60])
        second.playing = nil
        try await second.sync()
        try await first.sync()
        #expect(first.phone.positions == [book.id: 60])
    }

    @Test func conflictWaitsAndTheDecisionReachesBothDevices() async throws {
        let (first, second) = try await pair {
            $0.phone.playlists = [PhonePlaylist(id: UUID(), name: "Mix", tracks: [try track("a")])]
        }
        first.phone.playlists[0].tracks = [try track("a"), try track("computer")]
        second.phone.playlists[0].tracks = [try track("a"), try track("phone")]
        try await first.sync()
        try await second.sync()
        #expect(second.phone.playlists[0].tracks.map(\.title) == ["a", "phone"])
        let conflict = try #require(try await second.status().state.conflicts.first)
        #expect(conflict.title == "Mix" && conflict.canKeepBoth)

        await #expect(throws: DriveError.changed) {
            try await second.sync(.resolve(index: 0, key: "other", .local))
        }
        try await second.sync(.resolve(index: 0, key: conflict.key, .local))
        #expect(try await second.status().state.conflicts.isEmpty)
        try await first.sync()
        #expect(first.phone.playlists[0].tracks.map(\.title) == ["a", "phone"])
    }

    @Test func previewWritesNothingAndNamesBothDirections() async throws {
        let first = try DriveTestDevice(drive), second = try DriveTestDevice(drive)
        first.phone.favorites = [try track("computer")]
        let created = try #require(try await first.connect("Računalnik", secret: Self.password))
        #expect(created.changes.map(\.key) == [address("computer")])
        #expect(drive.stateFile == nil)
        try await first.merge()
        let key = try #require(try await first.engine.recoveryKey())
        let before = try #require(drive.stateFile).data

        second.phone.favorites = [try track("phone")]
        // The recovery key connects without an approval.
        let preview = try #require(try await second.connect("iPhone", secret: " \(key)\n"))
        #expect(preview.changes.filter { $0.target == .phone }.map(\.key) == [address("computer")])
        #expect(preview.changes.filter { $0.target == .computer }.map(\.key) == [address("phone")])
        #expect(drive.stateFile?.data == before)
        #expect(second.phone.favorites.map(\.title) == ["phone"])
        try await second.merge()
        #expect(Set(second.phone.favorites.map(\.title)) == ["phone", "computer"])
    }

    @Test func wrongSecretOpensAndChangesNothing() async throws {
        let first = try DriveTestDevice(drive), second = try DriveTestDevice(drive)
        first.phone.favorites = [try track("a")]
        _ = try await first.connect("Računalnik", secret: Self.password)
        try await first.merge()
        let before = try #require(drive.stateFile).data
        for secret in ["napačno geslo", String(repeating: "A", count: 43)] {
            await #expect(throws: DriveError.locked) { _ = try await second.connect("iPhone", secret: secret) }
        }
        #expect(drive.stateFile?.data == before)
        #expect(second.phone == PhoneData())
        // Neither the file nor anything on the phone's disk holds the password.
        #expect(before.range(of: Data(Self.password.utf8)) == nil)
        let files = FileManager.default.enumerator(at: first.root, includingPropertiesForKeys: nil)?.allObjects as? [URL]
        for file in try #require(files) where !file.hasDirectoryPath {
            #expect(try Data(contentsOf: file).range(of: Data(Self.password.utf8)) == nil)
        }
    }

    @Test("A lost or failed write repeats without losing anything", arguments: [true, false])
    func interruptedWrite(reachesGoogle: Bool) async throws {
        let (first, second) = try await pair { $0.phone.favorites = [try track("a")] }
        second.phone.favorites.append(try track("b"))
        // Every attempt of this pass fails.
        drive.fail("PUT", status: 503, runs: reachesGoogle, times: 4)
        await #expect(throws: (any Error).self) { try await second.sync() }
        #expect(second.phone.favorites.map(\.title) == ["a", "b"])
        drive.state.withLock { $0.faults = [] }
        try await second.sync()
        try await first.sync()
        #expect(Set(first.phone.favorites.map(\.title)) == ["a", "b"])
        #expect(try await second.status().state.conflicts.isEmpty)
    }

    @Test func anotherWriterDuringTheUploadIsMergedNotOverwritten() async throws {
        let (first, second) = try await pair()
        first.phone.favorites = [try track("computer")]
        try await first.sync()
        let newer = try #require(drive.stateFile).data
        // Put the older version back and let the newer one arrive in the middle of the upload.
        let third = try DriveTestDevice(drive)
        _ = third
        second.phone.favorites = [try track("phone")]
        drive.state.withLock { $0.beforeWrite = { $0.replaceState(with: newer) } }
        try await second.sync()
        try await first.sync()
        #expect(Set(first.phone.favorites.map(\.title)) == ["computer", "phone"])
        #expect(Set(second.phone.favorites.map(\.title)) == ["computer", "phone"])
    }

    @Test("A newer format stops the sync", arguments: [
        #"{"version":2,"header":null,"data":""}"#, #"{"version":1,"header":{"version":2},"data":""}"#,
        #"{"version":1,"header":null,"data":"","extra":1}"#,
    ])
    func newerFormat(content: String) async throws {
        let (_, second) = try await pair { $0.phone.favorites = [try track("a")] }
        drive.replaceState(with: Data(content.utf8))
        let phone = second.phone
        await #expect(throws: DriveError.self) { try await second.sync() }
        #expect(drive.stateFile?.data == Data(content.utf8))
        #expect(second.phone == phone)
    }

    /// Content of the unencrypted state file.
    private func cloud() throws -> JSONValue {
        let envelope = try JSONText.parse(try #require(drive.stateFile).data)
        return try JSONText.parse(try #require(envelope["data"]?.text.flatMap { Data(base64Encoded: $0) }))
    }

    @Test func recordsThePhoneCannotShowStayExactlyAsTheyWere() async throws {
        let (first, second) = try await pair { $0.phone.favorites = [try track("a")] }
        let foreign = #"{"changed_ms":5,"device":"pc","value":{"kind":"youtube","title":"V","url":"https://www.youtube.com/watch?v=1","duration_seconds":213.0,"duration":0.1234567890123456}}"#
        let spotify = #"{"changed_ms":6,"device":"pc","value":{"kind":"spotify_track","title":"S","spotify_uri":"spotify:track:1","url":"spotify:track:1"}}"#
        // The engine names a favorite by the digest of its address.
        func digest(_ text: String) -> String {
            ":" + SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        }
        let ids = [digest("https://www.youtube.com/watch?v=1"), digest("spotify:track:1")]
        let podcasts = #"{":p":{"changed_ms":7,"device":"pc","value":{"title":"P","url":"https://example.org/rss","speed_preset":1.0}}}"#
        var content = try cloud()
        var data = try #require(content["data"])
        var favorites = try #require(data["favorites"])
        for (id, record) in zip(ids, [foreign, spotify]) {
            favorites = favorites.setting(id, to: try JSONText.parse(Data(record.utf8)))
        }
        data = data.setting("favorites", to: favorites).setting("podcasts", to: try JSONText.parse(Data(podcasts.utf8)))
        content = content.setting("data", to: data)
        let body = JSONText.data(content).base64EncodedString()
        drive.replaceState(with: Data(#"{"version":1,"header":null,"data":"\#(body)"}"#.utf8))

        try await second.sync()
        #expect(second.phone.favorites.map(\.title) == ["a"])
        second.phone.favorites.append(try track("b"))
        try await second.sync()
        second.phone.favorites.removeAll { $0.title == "a" }
        try await second.sync()
        let after = try cloud()
        for (id, record) in zip(ids, [foreign, spotify]) {
            #expect(try after["data"]?["favorites"]?[id] == JSONText.parse(Data(record.utf8)))
        }
        #expect(try after["data"]?["podcasts"] == JSONText.parse(Data(podcasts.utf8)))
        try await first.sync()
        #expect(first.phone.favorites.map(\.title) == ["b"])
    }

    @Test func aTurnedOffCategoryIsNeitherSentNorDeleted() async throws {
        let (first, second) = try await pair { $0.phone.favorites = [try track("a")] }
        try await second.engine.setCategories([.positions])
        second.phone.favorites = [try track("mine")]
        try await second.sync()
        first.phone.favorites.append(try track("b"))
        try await first.sync()
        try await second.sync()
        #expect(first.phone.favorites.map(\.title) == ["a", "b"])
        #expect(second.phone.favorites.map(\.title) == ["mine"])
    }

    @Test func aLostFileIsNotAListOfDeletions() async throws {
        let (first, second) = try await pair { $0.phone.favorites = [try track("a")] }
        try FileManager.default.removeItem(at: second.store.data.appending(path: SyncCategory.favorites.fileName))
        await #expect(throws: DriveError.local) { try await second.sync() }
        try await first.sync()
        #expect(first.phone.favorites.map(\.title) == ["a"])
    }

    @MainActor @Test func restoringRequiresPersistentlyPausedSync() async throws {
        let device = try DriveTestDevice(drive)
        _ = try await device.connect("iPhone")
        try await device.merge()
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let model = DriveSyncModel(
            library: fixture.library, player: fixture.player,
            configuration: DriveConfiguration(clientID: "test.apps.googleusercontent.com"),
            store: device.store, http: drive.http, secrets: device.secrets
        )
        // A restore can start before the first status refresh.
        #expect(try await model.pauseForRestore())
        #expect(try await device.status().isAutomatic == false)
        #expect(try await !model.pauseForRestore())
        try Data("damaged".utf8).write(to: device.root.appending(path: "record.json"))
        await #expect(throws: DriveError.local) { try await model.pauseForRestore() }
    }

    @Test func undoRestoresThePhoneAndTakesNothingFromTheComputer() async throws {
        let (first, second) = try await pair { $0.phone.favorites = [try track("a")] }
        let before = second.phone
        first.phone.favorites.append(try track("b"))
        try await first.sync()
        try await second.sync()
        #expect(second.phone.favorites.count == 2)

        second.phone = try await second.engine.undo()
        #expect(second.phone == before)
        #expect(try await second.status().isAutomatic == false)
        try await second.sync()
        try await first.sync()
        #expect(first.phone.favorites.count == 2)
        #expect(second.phone.favorites.count == 2)
    }

    @Test func desktopBackupsAreNeitherJoinedNorRemoved() async throws {
        let copies = (0..<30).map { day in
            FakeDrive.File(
                id: "backup-\(day)", name: "automatic-\(day)-2.1.0-PC.apricot", space: "drive",
                type: "application/octet-stream", isMarked: true, data: Data("full".utf8),
                created: .now.addingTimeInterval(-86_400 * Double(day))
            )
        }
        drive.state.withLock { $0.files = copies }
        let (_, second) = try await pair { $0.phone.favorites = [try track("a")] }
        second.phone.favorites.append(try track("b"))
        try await second.sync()
        #expect(drive.state.withLock { $0.files.filter { $0.space == "drive" }.map(\.id) } == copies.map(\.id))
    }

    private func feed(_ name: String, hasLogin: Bool? = nil) throws -> (feed: PodcastFeed, track: Track) {
        var feed = PodcastFeed(url: try #require(URL(string: "https://example.org/\(name)")))
        feed.hasLogin = hasLogin
        let episode = PodcastEpisode(
            id: PodcastEpisode.makeID(feedID: feed.id, guid: "1", url: nil, title: name), title: name,
            mediaURL: URL(string: address(name))
        )
        feed.episodes = [episode]
        return (feed, try #require(feed.track(for: episode)))
    }

    /// As `PhoneData.init(library:feeds:)` does it.
    private func subscribe(_ device: DriveTestDevice, to feeds: [PodcastFeed]) {
        device.phone.feeds = Dictionary(uniqueKeysWithValues: feeds.map { ($0.id, $0.hasLogin == true) })
        device.phone.tracks = feeds.flatMap { feed in feed.episodes.compactMap { feed.track(for: $0) } }
    }

    @Test("A podcast that is gone deletes no positions", arguments: [true, false])
    func unsubscribing(remembers: Bool) async throws {
        let (first, second) = try await pair()
        let (feed, episode) = try feed("show")
        subscribe(second, to: [feed])
        second.phone.positions = [episode.id: 100, address("book"): 200]
        try await second.sync()
        try await first.sync()
        #expect(first.phone.positions[address("show")] == 100)

        // Versions before the memory left only the shared state.
        if !remembers { try FileManager.default.removeItem(at: second.root.appending(path: "episodes.json")) }
        subscribe(second, to: [])
        try await second.sync()
        try await first.sync()
        #expect(first.phone.positions[address("show")] == 100)
        guard remembers else { return }

        // The position still follows the other device, and a real deletion still arrives.
        first.phone.positions[address("show")] = 300
        try await first.sync()
        second.phone.positions[address("book")] = nil
        try await second.sync()
        try await first.sync()
        #expect(second.phone.positions == [episode.id: 300])
        #expect(first.phone.positions == [address("show"): 300])
    }

    @Test func positionReceivedForAnEpisodeOutlivesItsPodcast() async throws {
        let (first, second) = try await pair()
        let (feed, episode) = try feed("show")
        subscribe(second, to: [feed])
        first.phone.positions = [address("show"): 100]
        try await first.sync()
        try await second.sync()
        #expect(second.phone.positions == [episode.id: 100])
        subscribe(second, to: [])
        try await second.sync()
        try await first.sync()
        #expect(first.phone.positions == [address("show"): 100])
    }

    @Test func aLivePositionIsNotHiddenByARememberedOne() async throws {
        let (first, second) = try await pair()
        let (feed, episode) = try feed("show")
        subscribe(second, to: [feed])
        second.phone.positions = [episode.id: 100]
        try await second.sync()
        subscribe(second, to: [])
        // The same episode from Listen later, known by its address.
        second.phone.later = [try track("show")]
        second.phone.positions[address("show")] = 500
        try await second.sync()
        try await first.sync()
        #expect(first.phone.positions == [address("show"): 500])
        #expect(second.phone.positions[address("show")] == 500)
    }

    @Test func aRememberedPositionContinuesUnderTheAddress() async throws {
        let (first, second) = try await pair()
        let (feed, episode) = try feed("show")
        subscribe(second, to: [feed])
        second.phone.positions = [episode.id: 1200]
        try await second.sync()
        subscribe(second, to: [])
        try await first.sync()
        first.phone.later = [try track("show")]
        try await first.sync()
        try await second.sync()
        #expect(second.phone.positions == [episode.id: 1200, address("show"): 1200])
    }

    @Test func anInterruptedSecondRestoreDeletesNothingElsewhere() async throws {
        let (first, second) = try await pair { $0.phone.favorites = [try track("a"), try track("b")] }
        #expect(second.phone.favorites.count == 2)
        // A backup without one favourite, and the app ends while the next restore begins.
        _ = try await second.engine.pauseForRestore()
        second.phone.favorites = [try track("a")]
        try await second.engine.capture(second.current, beforeRestore: true)
        try await second.sync()
        try await first.sync()
        #expect(first.phone.favorites.count == 2)
        #expect(second.phone.favorites.count == 2)
    }

    @Test func episodesOfAPodcastWithALoginStayOnThePhone() async throws {
        let (first, second) = try await pair { $0.phone.favorites = [try track("private"), try track("a")] }
        let (feed, episode) = try feed("private", hasLogin: true)
        // Only its podcast tells that this one is private. It has no saved position.
        let (unheardFeed, unheard) = try self.feed("unheard", hasLogin: true)
        let (_, other) = try self.feed("other")
        subscribe(second, to: [feed, unheardFeed])
        second.phone.favorites = [try track("a")]
        second.phone.later = [episode, unheard]
        second.phone.history = [unheard, episode]
        second.phone.positions = [episode.id: 100]
        second.phone.playlists = [PhonePlaylist(id: UUID(), name: "Mix", tracks: [episode, unheard, other])]
        second.phone.bookmarks = [PhoneBookmark(id: UUID(), track: unheard, seconds: 5, name: "B")]
        for isSubscribed in [true, false] {
            // The login is remembered after the podcast is gone.
            if !isSubscribed { subscribe(second, to: []) }
            try await second.sync()
            try await first.sync()
            #expect(first.phone.later.isEmpty && first.phone.history.isEmpty && first.phone.positions.isEmpty)
            #expect(first.phone.bookmarks.isEmpty)
            #expect(first.phone.playlists.first?.tracks.map(\.url) == [other.url])
            // The record another device shared stays there.
            #expect(Set(first.phone.favorites.map(\.title)) == ["private", "a"])
        }
        #expect(second.phone.later == [episode, unheard] && second.phone.positions == [episode.id: 100])
    }

    @Test("A change after the preview needs a new agreement", arguments: [true, false])
    func changedFirstMerge(onThePhone: Bool) async throws {
        let first = try DriveTestDevice(drive), second = try DriveTestDevice(drive)
        first.phone.favorites = [try track("a")]
        _ = try await first.connect("Računalnik", secret: Self.password)
        try await first.merge()
        let key = try #require(try await first.engine.recoveryKey())
        _ = try #require(try await second.connect("iPhone", secret: key))
        let changed = onThePhone ? second : first
        changed.phone.favorites.append(try track("new"))
        if !onThePhone { try await first.sync() }
        let before = drive.stateFile?.data

        await #expect(throws: DriveError.changed) { try await second.merge() }
        #expect(drive.stateFile?.data == before)
        // Nothing is left to confirm without another preview.
        await #expect(throws: DriveError.changed) { try await second.merge() }
        try await second.engine.capture(second.current)
        let preview = try #require(try await second.engine.prepareFirst(second.current))
        #expect(preview.changes.contains { $0.key == address("new") })
        try await second.merge()
        #expect(Set(second.phone.favorites.map(\.title)) == ["a", "new"])
    }

    @Test func aWriteDuringTheFirstUploadAlsoNeedsANewAgreement() async throws {
        let first = try DriveTestDevice(drive), second = try DriveTestDevice(drive)
        _ = try await first.connect("Računalnik", secret: Self.password)
        try await first.merge()
        let key = try #require(try await first.engine.recoveryKey())
        _ = try #require(try await second.connect("iPhone", secret: key))
        let state = try #require(drive.stateFile).data
        drive.state.withLock { $0.beforeWrite = { $0.replaceState(with: state) } }
        await #expect(throws: DriveError.changed) { try await second.merge() }
        #expect(drive.stateFile?.data == state)
    }

    @Test func theMovingPositionOfTheOpenItemDoesNotAskAgain() async throws {
        let device = try DriveTestDevice(drive)
        let book = try track("book")
        device.phone.positions = [book.id: 10]
        _ = try await device.connect("iPhone")
        device.playing = book
        device.phone.positions = [book.id: 20]
        try await device.merge()
        #expect(device.phone.positions == [book.id: 20])
    }

    @Test func encryptionTurnedOnElsewhereOpensWithItsSecret() async throws {
        let (_, second) = try await pair { $0.phone.favorites = [try track("a")] }
        #expect(try await second.status().state.encrypt == false)
        // Encrypted data of another device in place of the plain one.
        let other = FakeDrive()
        let computer = try DriveTestDevice(other)
        computer.phone.favorites = [try track("b")]
        _ = try await computer.connect("Računalnik", secret: Self.password)
        try await computer.merge()
        let key = try #require(try await computer.engine.recoveryKey())
        drive.replaceState(with: try #require(other.stateFile).data)

        await #expect(throws: DriveError.locked) { try await second.sync() }
        try await second.engine.unlock(key)
        #expect(try await second.status().state.encrypt)
        try await second.sync()
        #expect(Set(second.phone.favorites.map(\.title)) == ["a", "b"])
    }

    @Test func syncAfterARestoreDeletesAndRewindsNothing() async throws {
        let (first, second) = try await pair { $0.phone.favorites = [try track("old")] }
        let backup = second.phone
        second.phone.favorites.append(try track("new"))
        second.phone.positions = [address("book"): 900, address("played"): 900]
        try await second.sync()
        try await first.sync()

        #expect(try await second.engine.pauseForRestore())
        second.phone = backup
        second.phone.positions = [address("book"): 100, address("played"): 100]
        // Played after the restore, so this one is the listener's own.
        second.played = [address("played"): .now.addingTimeInterval(5)]
        try await second.sync()
        try await first.sync()
        for device in [first, second] {
            #expect(Set(device.phone.favorites.map(\.title)) == ["old", "new"])
            #expect(device.phone.positions == [address("book"): 900, address("played"): 100])
        }
        // From here on a deletion is a deletion again.
        second.phone.favorites.removeAll { $0.title == "old" }
        try await second.sync()
        try await first.sync()
        #expect(first.phone.favorites.map(\.title) == ["new"])
    }

    @Test func newHistoryRowsKeepTheirRealTimes() async throws {
        let (_, second) = try await pair()
        let a = try track("a"), b = try track("b"), c = try track("c")
        let times = [a.id: Date(timeIntervalSince1970: 2000), c.id: Date(timeIntervalSince1970: 1000)]
        second.phone.history = [a, b, c]
        second.played = times
        try await second.sync()
        let rows = try second.rows(.history)
        #expect(rows.map { $0["title"]?.text } == ["a", "b", "c"])
        #expect(rows[0]["timestamp"]?.seconds == 2000 && rows[2]["timestamp"]?.seconds == 1000)
        // Without its own time it is just newer than the one it came after.
        let unknown = try #require(rows[1]["timestamp"]?.seconds)
        #expect(unknown > 1000 && unknown < 1001)
    }

    @Test func aHistoryTimeUnknownToThePhoneNeverBeatsAKnownOne() async throws {
        let (first, second) = try await pair()
        let a = try track("a"), b = try track("b")
        first.phone.history = [a, b]
        first.played = [a.id: Date(timeIntervalSince1970: 2000), b.id: Date(timeIntervalSince1970: 1000)]
        try await first.sync()
        try await second.sync()

        // Connected anew, rows that came from the computer have no time here.
        try await second.engine.disconnect()
        second.phone.history.append(try track("old"))
        _ = try await second.connect("iPhone")
        let times = try second.rows(.history).compactMap { $0["timestamp"]?.seconds }
        #expect(times.count == 3 && times.allSatisfy { $0 > 0 && $0 < 1 })
        #expect(times == times.sorted(by: >))
        let id = try await second.status().state.device
        try await first.sync(.approve(device: id))
        _ = try await second.engine.prepareFirst(second.current)
        try await second.merge()
        try await first.sync()
        #expect(first.phone.history.map(\.title) == ["a", "b", "old"])
        #expect(try first.rows(.history).compactMap { $0["timestamp"]?.seconds }.prefix(2) == [2000, 1000])
    }

    @Test func playingAgainOnOneDeviceMovesTheItemUpOnTheOther() async throws {
        let (first, second) = try await pair()
        let a = try track("a"), b = try track("b")
        first.phone.history = [b, a]
        first.played = [a.id: .now.addingTimeInterval(-200), b.id: .now.addingTimeInterval(-100)]
        try await first.sync()
        try await second.sync()
        #expect(second.phone.history.map(\.title) == ["b", "a"])
        second.phone.history = [a, b]
        second.played = [a.id: .now.addingTimeInterval(5)]
        try await second.sync()
        try await first.sync()
        #expect(first.phone.history.map(\.title) == ["a", "b"])
    }

    @Test func nothingIsDownloadedWhenNothingChanged() async throws {
        let (_, second) = try await pair { $0.phone.favorites = [try track("a")] }
        try await second.sync()
        let count = drive.sent.count
        #expect(try await second.sync() == false)
        #expect(drive.sent.count == count + 2)
    }
}
