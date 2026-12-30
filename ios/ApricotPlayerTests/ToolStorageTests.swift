import Foundation
import Testing
@testable import ApricotPlayer

struct ToolStorageTests {
    @Test func makesSafeFileNames() {
        #expect(ToolStorage.fileName(from: "AC/DC: ../v živo") == "AC DC  .. v živo")
        #expect(!ToolStorage.fileName(from: " .. ").isEmpty)
        #expect(ToolStorage.fileName(from: String(repeating: "č", count: 300)).utf8.count <= 200)
    }

    @Test func neverReusesAnExistingName() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data().write(to: folder.appending(path: "Ime.wav"))
        #expect(ToolStorage.availableURL(in: folder, title: "Ime", fileExtension: "wav").lastPathComponent == "Ime (2).wav")
    }

    @Test func mirrorsFoldersForEqualFileNames() {
        let root = URL(filePath: "/out", directoryHint: .isDirectory)
        let folder = URL(filePath: "/music/Zbirka", directoryHint: .isDirectory)
        let result = ToolStorage.mirroredDirectory(for: folder.appending(path: "Album/CD 1/01.mp3"), in: folder, below: root)
        #expect(result.pathComponents == ["/", "out", "Zbirka", "Album", "CD 1"])
    }
}
