import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// An imported file for the share sheet. Files on disk have generated names, so the copy gets the title.
struct SharedFile: Transferable, Identifiable, Sendable {
    let url: URL
    let name: String

    var id: URL { url }

    static let folder = URL.temporaryDirectory.appending(path: "ApricotShare", directoryHint: .isDirectory)

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { file in
            SentTransferredFile(try file.namedCopy())
        }
    }

    /// The system clones files on the same disk, so this takes no time or space.
    func namedCopy() throws -> URL {
        let folder = Self.folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: "\(ToolStorage.fileName(from: name)).\(url.pathExtension)")
        try FileManager.default.copyItem(at: url, to: copy)
        return copy
    }

    /// A transfer to another device can outlive the share sheet, so only copies from earlier days go.
    static func removeOldCopies() {
        let copies = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for copy in copies {
            let date = (try? copy.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            if date < .now.addingTimeInterval(-86_400) { try? FileManager.default.removeItem(at: copy) }
        }
    }
}

extension Library {
    /// One entry for each file, also when several tracks of a CUE sheet are chosen.
    static func sharedFiles(_ tracks: [Track]) -> [SharedFile] {
        var seen = Set<URL>()
        return tracks.filter(isImported).compactMap { track in
            let url = remap(track.url)
            guard seen.insert(url).inserted else { return nil }
            return SharedFile(url: url, name: track.segment == nil ? track.title : track.tags?.album ?? track.title)
        }
    }
}
