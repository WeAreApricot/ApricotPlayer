import Foundation
import Testing
@testable import ApricotPlayer

/// The backup is synthetic. It was made once with `Vault::create` and
/// `encrypt("backup", …)` of the desktop's vault.rs and holds one favorite.
struct SyncVaultTests {
    private static let password = "synthetic geslo č"
    private static let recovery = "f13eOVg7Ygk2z8bQtWnIpxDMoT8g2J17-MAyHSSnPFs"
    private static let address = "https://media.example.com/a.mp3"
    private static let header = #"""
        {"version":1,"salt":[102,209,195,158,154,140,1,41,188,240,143,231,157,30,124,74],\#
        "password":"OXhlwC0u7fJvveG6-LSimF4JM6B_Yx8vfF4kJS_iNsHU68klxFMxWUj96zyBCQKZpL20LSh-WpBJT0Dtr87UUn2VpldF6UsU",\#
        "recovery":"6qti4LnRuzDbb5yvlTIbmsZbYKiDQ_8FtunGa_wZyojXQe3_cL0kle4ROnirXY90YGGHpqcrstFvCW3tQM14iA0xVljl2Go4"}
        """#
    private static let data = """
        ZfHkDelTWfF3kAm9BahCpBFtCVfrEkbTAURALnD/PqLu9kP66VlS0fj9ZcBEiEd9YRv05weLDK2Z1ntXRTwg0HDO\
        719LXfdJH8gFBiMt74dyq1B7brqe+nYHJoF5gPS6UAeC1CqSSBH3LAfBcwagcCPm/8mAzP3urmGPttEuNfa+A8WB\
        2TaW5Btv9Cmy1pxCfUp7N+zTvfVkDcy8Ze9Y948gmPnVRq0Y+i/10X4QqwpKTy6Mw37+qHJKdXqeinIzRDzI2gcd\
        Y8jpirey9shoPHD3bz/FXUs=
        """

    private static func archive(header: String = header, data: String = data) -> Data {
        Data(#"{"version":1,"header":\#(header),"data":"\#(data)"}"#.utf8)
    }

    @MainActor private func withFiles(_ body: (URL, SyncStore) async throws -> Void) async throws {
        let root = URL.temporaryDirectory.appending(path: "vault-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try await body(root, SyncStore(directory: root.appending(path: "store")))
    }

    @Test("Either secret opens a desktop backup", arguments: [password, recovery, " \(recovery)\n"])
    func opens(secret: String) throws {
        let desktop = try DesktopArchive.read(Self.archive(), name: "a", secret: secret)
        #expect(desktop.snapshot(hiding: []).records == [.favorites: [Self.address: .item]])
    }

    @Test func wrongSecretIsNotDamage() throws {
        for secret in ["", "wrong", Self.password + " "] {
            #expect(throws: SyncError.wrongSecret) {
                try DesktopArchive.read(Self.archive(), name: "a", secret: secret)
            }
        }
        let changed = Self.archive(data: "AAAA" + Self.data.dropFirst(4))
        #expect(throws: SyncError.damaged("a")) {
            try DesktopArchive.read(changed, name: "a", secret: Self.recovery)
        }
    }

    @Test func newerHeaderStopsBeforeAskingForTheSecret() {
        #expect(throws: SyncError.newerFormat) {
            try DesktopArchive.read(Self.archive(header: #"{"version":2}"#), name: "a")
        }
    }

    @Test @MainActor func importAsksPreviewsAndWritesNothing() async throws {
        try await withFiles { root, store in
            let backup = root.appending(path: "manual.apricot")
            let later = root.appending(path: "listen-later.json")
            try Self.archive().write(to: backup)
            try Data(#"[{"title":"b","kind":"audio","url":"https://media.example.com/b.mp3"}]"#.utf8).write(to: later)
            let library = Library(file: root.appending(path: "library.json"))
            let model = SyncModel(store: store)

            await model.importFiles(.success([backup, later]), library: library)
            let question = try #require(model.locked)
            #expect(question.lockedNames == ["manual.apricot"])
            #expect(model.preview == nil)

            await model.unlock(question, secret: "wrong", library: library)
            #expect(model.unlockError != nil)
            #expect(model.locked != nil)
            #expect(model.notice == nil)

            await model.unlock(question, secret: Self.password, library: library)
            #expect(model.unlockError == nil)
            #expect(model.locked == nil)
            #expect(model.preview == nil, "The preview waits until the question has closed.")
            model.unlockClosed()
            let preview = try #require(model.preview)
            #expect(preview.folder == nil)
            #expect(preview.plan.changes(choices: [:], deleting: false).map(\.category) == [.favorites, .later])

            #expect(library.favorites.isEmpty)
            #expect(library.later.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: store.directory.path(percentEncoded: false)))
            #expect(try Data(contentsOf: backup) == Self.archive())
        }
    }

    @Test @MainActor func damagedBackupClosesTheQuestionWithANotice() async throws {
        try await withFiles { root, store in
            let backup = root.appending(path: "manual.apricot")
            try Self.archive(data: "AAAA").write(to: backup)
            let library = Library(file: root.appending(path: "library.json"))
            let model = SyncModel(store: store)
            await model.importFiles(.success([backup]), library: library)
            await model.unlock(try #require(model.locked), secret: Self.recovery, library: library)
            #expect(model.locked == nil)
            #expect(model.notice == nil)
            model.unlockClosed()
            #expect(model.notice?.message == SyncError.damaged("manual.apricot").localizedDescription)
            #expect(model.preview == nil)
        }
    }
}
