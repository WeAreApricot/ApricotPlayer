import Foundation
import Testing
@testable import ApricotPlayer

struct StreamRecorderTests {
    @Test(arguments: [
        ("audio/mpeg", "", "mp3"), ("audio/aacp; charset=x", "", "aac"), ("application/octet-stream", "ID3", "mp3"),
        ("application/ogg", "OggS", nil), ("text/html", "<html>", nil),
    ] as [(String, String, String?)])
    func onlyStreamsOfFramesAreRecorded(type: String, head: String, result: String?) {
        #expect(StreamCapture.fileExtension(contentType: type, head: Data(head.utf8)) == result)
        #expect(StreamCapture.fileExtension(contentType: "", head: Data([0xFF, 0xF1, 0x50])) == "aac")
        #expect(StreamCapture.fileExtension(contentType: "", head: Data([0xFF, 0xFB, 0x90])) == "mp3")
    }

    @MainActor
    @Test func aStoppedRecordingIsSavedInTheLibrary() async throws {
        let folder = try TemporaryFolder()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TransportURLProtocol.self]
        let drafts = folder.url.appending(path: "drafts")
        let recorder = StreamRecorder(
            capture: StreamCapture(session: URLSession(configuration: configuration), freeSpace: { nil }),
            drafts: drafts, recordings: folder.url.appending(path: "done"))
        let library = Library(file: folder.url.appending(path: "library.json"))
        let url = try #require(URL(string: "https://recorded.test/live"))
        recorder.start(Track(title: "Radio: Ena", url: url, kind: .radio, id: "radio:1"), library: library)
        let deadline = ContinuousClock.now + .seconds(10)
        while recorder.state == .starting, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        recorder.stop()
        await recorder.finished()
        #expect(recorder.state == .idle)
        let track = try #require(library.tracks.first)
        #expect(track.title.hasPrefix("Radio  Ena, "))
        #expect(track.kind == .file)
        #expect(try Data(contentsOf: track.url).starts(with: Data("ID3".utf8)))
        #expect(try FileManager.default.contentsOfDirectory(atPath: drafts.path(percentEncoded: false)).isEmpty)
    }
}
