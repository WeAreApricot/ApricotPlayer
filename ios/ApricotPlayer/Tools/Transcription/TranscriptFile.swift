import CoreTransferable
import UniformTypeIdentifiers

/// A transcript as a file for sharing. It is written only when the listener picks where to send it.
struct TranscriptFile: Transferable, Sendable {
    let title: String
    let cues: [TranscriptCue]
    let format: TranscriptFormat

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { SentTransferredFile(try $0.write()) }
    }

    func write() throws -> URL {
        let folder = SharedFile.folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "\(ToolStorage.fileName(from: title)).\(format.rawValue)")
        try Data(format.text(of: cues).utf8).write(to: url)
        return url
    }
}
