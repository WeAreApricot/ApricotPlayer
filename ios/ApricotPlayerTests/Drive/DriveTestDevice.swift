import Foundation
import Testing
@testable import ApricotPlayer

/// One iPhone with its own storage, library values and Keychain.
final class DriveTestDevice {
    let engine: DriveSyncEngine
    let store: DriveStore
    let secrets = MemorySecretStore()
    let root: URL
    var phone = PhoneData()
    var played: [String: Date] = [:]
    var playing: Track?

    init(_ drive: FakeDrive) throws {
        root = URL.temporaryDirectory.appending(path: "drive-\(UUID())", directoryHint: .isDirectory)
        store = DriveStore(directory: root)
        try secrets.write(Data("refresh".utf8), for: "drive.refresh")
        let configuration = try #require(DriveConfiguration(clientID: "test.apps.googleusercontent.com"))
        let account = GoogleAccount(configuration: configuration, http: drive.http, secrets: secrets)
        engine = DriveSyncEngine(
            store: store, drive: GoogleDrive(http: drive.http, token: { try await account.token(replacing: $0) }, sleep: { _ in }),
            secrets: secrets
        )
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    var current: DriveSyncEngine.Phone { .init(data: phone, played: played) }

    /// The steps of `DriveSyncModel`, without the library.
    func connect(_ name: String, secret: String? = nil) async throws -> DriveFirstMerge? {
        try await engine.connect(DriveSetup(name: name, secret: secret), to: try await engine.inspect())
        try await engine.capture(current)
        return try await engine.prepareFirst(current)
    }

    func merge() async throws {
        try await engine.confirmFirst(current, current: playing)
        try await adopt()
    }

    @discardableResult
    func sync(_ job: DriveBridge.Job = .sync) async throws -> Bool {
        try await engine.capture(current)
        let isChanged = try await engine.pass(job)
        try await adopt()
        return isChanged
    }

    func adopt() async throws {
        let incoming = try await engine.incoming(current, playing: playing)
        try await engine.settle(incoming, before: phone)
        phone = incoming.phone
    }

    func status() async throws -> DriveStatus { try #require(await engine.status()) }

    /// Reads one of the desktop files the engine works on.
    func rows(_ category: SyncCategory) throws -> [JSONValue] {
        try #require(JSONText.parse(Data(contentsOf: store.data.appending(path: category.fileName))).items)
    }
}
