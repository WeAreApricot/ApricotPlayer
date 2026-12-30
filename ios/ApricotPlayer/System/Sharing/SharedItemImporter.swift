import Foundation

/// Takes over what the share sheet left. A batch is deleted only after the library is saved. Files and tracks
/// get their names from the batch, so a batch read again after an interruption adds nothing twice.
@MainActor
final class SharedItemImporter {
    struct Result: Equatable {
        var added = 0
        var refused = 0
        var toPlay: [Track] = []
        var isStorageFull = false

        var problem: String? {
            if isStorageFull { return String(localized: "Deljene vsebine še ni bilo mogoče shraniti. Ostala je pripravljena za naslednji poskus. Preveri prostor na iPhonu.") }
            if refused > 0 { return String(localized: "Nekaterih deljenih vnosov ApricotPlayer ne more predvajati. Število izpuščenih: \(refused)") }
            return nil
        }
    }

    private let inbox: ShareInbox
    private let documents: URL
    /// Batches of this run whose folder could not be deleted. They must not play again at every opening.
    private var finished: Set<UUID> = []

    init(inbox: ShareInbox, documents: URL = .documentsDirectory) {
        self.inbox = inbox
        self.documents = documents
    }

    func receive(into library: Library) -> Result {
        var result = Result()
        for batch in inbox.waiting() where !finished.contains(batch.id) {
            var tracks: [Track] = []
            var refused = 0
            do {
                for (number, content) in batch.contents.enumerated() {
                    if let track = try track(content, number: number, of: batch) { tracks.append(track) } else { refused += 1 }
                }
                add(tracks, of: batch, to: library)
                try library.saveNow()
            } catch {
                // The batch stays in the inbox for the next time.
                ErrorLog.shared.record(.sharing, error)
                result.isStorageFull = true
                break
            }
            finished.insert(batch.id)
            do { try inbox.remove(batch) } catch { ErrorLog.shared.record(.sharing, error) }
            result.added += tracks.count
            result.refused += refused
            if batch.action == .play { result.toPlay += tracks }
        }
        inbox.removeAbandonedDrafts()
        return result
    }

    private func add(_ tracks: [Track], of batch: SharedBatch, to library: Library) {
        // Files always belong to the library, or nothing would show the space they take.
        library.add(tracks.filter { $0.kind == .file || batch.action == .library })
        guard batch.action == .later else { return }
        let known = Set(library.later.map(\.id))
        library.later.insert(contentsOf: tracks.filter { !known.contains($0.id) }, at: 0)
    }

    /// `nil` for something that can never be played.
    private func track(_ content: SharedBatch.Content, number: Int, of batch: SharedBatch) throws -> Track? {
        if let link = content.link {
            guard (try? SharedLink.check(link)) != nil else { return nil }
            return MediaImport.direct(link.absoluteString, name: content.title)
        }
        guard let fileName = content.fileName else { return nil }
        let source = inbox.file(fileName, of: batch)
        let name = "\(batch.id.uuidString)-\(number).\(source.pathExtension)"
        let destination = documents.appending(path: "Media").appending(component: name)
        // A file that is already in place was moved before an interruption.
        if !FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
            guard FileManager.default.fileExists(atPath: source.path(percentEncoded: false)) else { return nil }
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: source, to: destination)
        }
        return Track(title: content.title, url: destination, kind: .file, id: "local:Media/\(name)")
    }
}
