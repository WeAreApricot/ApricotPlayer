import Foundation

struct ExportRequest: Equatable, Sendable {
    var source: URL
    /// The picked folder that grants access to `source`. A picked file grants access to itself.
    var scope: URL?
    var directory: URL
    var title: String
    var subtitle = ""
    /// Counted from the start of `segment`, when there is one.
    var start = 0.0
    var end: Double?
    var effects = AudioEffects()
    var format = AudioExportFormat.aac
    var quality = AudioExportQuality.standard
    var rate = AudioExportRate.source
    var isMono = false
    /// A library recording. Its file is found only when its turn comes, because it may still be in the cloud.
    var track: Track?
    var segment: MediaSegment?
}

extension ExportRequest {
    init(track: Track, directory: URL, title: String) {
        self.init(source: track.url, directory: directory, title: title, subtitle: track.subtitle, track: track)
    }

    /// Points to the file of the recording, ready for reading.
    @MainActor
    func resolved(in library: Library) async throws -> ExportRequest {
        guard let track else { return self }
        let file = try await LocalAudio.open(track, library: library)
        var request = self
        request.source = file.url
        request.scope = file.scope
        request.segment = file.segment
        return request
    }
}
