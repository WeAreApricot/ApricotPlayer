import Foundation
import Testing
@testable import ApricotPlayer

struct VaultFilesTests {
    let folder: VaultTestFolder
    let files: VaultFiles

    init() throws {
        folder = try VaultTestFolder()
        files = folder.files
    }

    private func install(_ archive: VaultTestArchive) async throws -> VaultSavedTitle {
        let payload = VaultClient.Payload(file: try folder.write(archive.data()))
        return try await files.install(payload, as: VaultSample.show)
    }

    private func contents(_ saved: VaultSavedTitle) throws -> [String] {
        try files.tracks(of: saved).map { try String(contentsOf: $0.url, encoding: .utf8) }
    }

    @Test func unpacksEpisodesInNaturalOrder() async throws {
        let saved = try await install(VaultTestArchive(files: [
            "Season 1/Ep 10.mp3": "ten", "Season 1/Ep 2.MP3": "two", "Season 1/": "", "cover.jpg": "x", "Season 1/old.wma": "w"
        ]))
        #expect(saved.recordings.map(\.name) == ["Ep 2", "Ep 10"])
        #expect(try contents(saved) == ["two", "ten"])
        #expect(saved.skipped == 1)
        #expect(files.savedTitles() == [saved])
        #expect(files.tracks(of: saved).first?.subtitle == "A Show, Season 1")
        #expect(files.tracks(of: saved).first?.id == "audiovault:7:Season 1/Ep 2.MP3")
    }

    @Test(arguments: [true, false], [true, false])
    func readsArchiveVariants(_ isLarge: Bool, _ isDeflated: Bool) async throws {
        let text = String(repeating: "zvok ", count: 300_000)
        var archive = VaultTestArchive([.init(name: "č.mp3", data: Data(text.utf8), isDeflated: isDeflated)])
        archive.isLarge = isLarge
        archive.comment = Data("comment".utf8)
        // ZIP packages must start with a member here, so the shift is checked on the reader itself.
        #expect(try contents(await install(archive)) == [text])
        archive.prefix = Data("stub".utf8)
        let reader = try VaultArchive(folder.write(archive.data()))
        try reader.extract(#require(reader.entries.first), to: folder.url.appending(path: "out")) { _ in }
        #expect(try String(contentsOf: folder.url.appending(path: "out"), encoding: .utf8) == text)
    }

    @Test(arguments: [
        VaultTestArchive.Member(name: "../a.mp3", data: Data("a".utf8)),
        .init(name: "/a.mp3", data: Data("a".utf8)),
        .init(name: "..\\a.mp3", data: Data("a".utf8)),
        .init(name: "C:/a.mp3", data: Data("a".utf8)),
        .init(name: "a.mp3", data: Data("a".utf8), flags: 0x801),
        .init(name: "a.mp3", data: Data("a".utf8), attributes: 0o120777 << 16),
        .init(name: "a.mp3", data: Data("a".utf8), size: 0xffff_fff0)
    ])
    func refusesUnsafePackage(_ member: VaultTestArchive.Member) async {
        await #expect(throws: VaultError.unsafePackage) { try await install(VaultTestArchive([member])) }
        #expect(leftovers().isEmpty)
    }

    @Test func refusesDuplicateNames() async {
        await #expect(throws: VaultError.unsafePackage) {
            try await install(VaultTestArchive(files: ["a.mp3": "1", "A.mp3": "2"]))
        }
    }

    @Test(arguments: [
        VaultTestArchive.Member(name: "a.mp3", data: Data("abc".utf8), crc: 1),
        .init(name: "a.mp3", data: Data("abc".utf8), size: 2),
        .init(name: "a.mp3", data: Data("abc".utf8), size: 4)
    ])
    func refusesDamagedMember(_ member: VaultTestArchive.Member) async {
        await #expect(throws: VaultError.damagedPackage) { try await install(VaultTestArchive([member])) }
        #expect(leftovers().isEmpty)
    }

    @Test func survivesTruncatedAndChangedPackages() throws {
        var archive = VaultTestArchive(files: ["a.mp3": "abc", "b.mp3": "def"])
        archive.isLarge = true
        let data = archive.data()
        for index in data.indices {
            var changed = data
            changed[index] ^= 0xff
            for candidate in [data.prefix(index), changed] {
                // Any error is fine. A crash or an endless loop is not.
                guard let reader = try? VaultArchive(folder.write(Data(candidate))) else { continue }
                for entry in reader.entries {
                    try? reader.extract(entry, to: folder.url.appending(path: "out")) { _ in }
                }
            }
        }
    }

    @Test func reportsPackageWithoutEpisodes() async {
        await #expect(throws: VaultError.noEpisodes) { try await install(VaultTestArchive(files: ["a.txt": "a"])) }
        await #expect(throws: VaultError.unsupportedAudio) { try await install(VaultTestArchive(files: ["a.wma": "a"])) }
    }

    @Test func storesSingleMovie() async throws {
        let payload = VaultClient.Payload(file: try folder.write(Data("sound".utf8)), suggestedName: "../x.mp3", contentType: "audio/mpeg")
        let saved = try await files.install(payload, as: VaultSample.movie)
        let track = try #require(files.tracks(of: saved).first)
        #expect(track.url.lastPathComponent == "Friends & Co Part 1.mp3")
        #expect(track.id == "audiovault:101")
        #expect(try contents(saved) == ["sound"])

        try files.delete(VaultSample.movie)
        #expect(files.savedTitles().isEmpty)
    }

    @Test func removesInterruptedDownload() throws {
        try FileManager.default.createDirectory(at: files.root.appending(path: ".partial-x"), withIntermediateDirectories: true)
        files.removePartial()
        #expect(leftovers().isEmpty)
    }

    private func leftovers() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: files.root.path)) ?? []
    }
}

extension VaultFilesTests {
    @Test func earlierDownloadsKeepTheirIdentity() throws {
        let film = VaultSavedTitle(title: VaultSample.movie, recordings: [.init(member: "a.mp3", name: "a", group: "", file: "1.mp3")])
        #expect(files.tracks(of: film).map(\.id) == ["audiovault:101:a.mp3"])
        var new = film
        new.sharesIdentity = true
        #expect(files.tracks(of: new).map(\.id) == ["audiovault:101"])
    }
}
