import Foundation
import Observation

/// Folders that are played in place, and the permissions to open them.
@MainActor
@Observable
final class FolderStore {
    static let shared = FolderStore()

    private(set) var sources: [FolderSource] = []
    /// Why the list could not be read or saved.
    var message: String?
    @ObservationIgnored private let file: URL

    var visible: [FolderSource] {
        sources.filter { !$0.isHidden }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    init(file: URL = .applicationSupportDirectory.appending(path: "folders-v1.json")) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else { return }
        do {
            sources = try JSONDecoder().decode([FolderSource].self, from: data)
        } catch {
            let backup = file.deletingPathExtension().appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: backup)
            message = FolderError.damagedList.localizedDescription
        }
    }

    func source(_ id: UUID) -> FolderSource? { sources.first { $0.id == id } }

    // MARK: Changes

    /// Adds a chosen folder. A folder that is already known returns with its old identity.
    @discardableResult
    func add(_ url: URL) async throws -> FolderSource {
        let bookmark = try await FolderReader.bookmark(url)
        let path = url.standardizedFileURL.path(percentEncoded: false)
        for source in sources {
            guard let known = try? await FolderReader.open(source).root,
                  known.standardizedFileURL.path(percentEncoded: false) == path else { continue }
            change(source.id) {
                $0.bookmark = bookmark
                $0.isHidden = false
            }
            return self.source(source.id) ?? source
        }
        let source = FolderSource(id: UUID(), name: url.lastPathComponent, bookmark: bookmark)
        sources.append(source)
        save()
        return source
    }

    /// Renews a lost permission. The recordings keep their identity.
    func choose(_ url: URL, for id: UUID) async throws {
        let bookmark = try await FolderReader.bookmark(url)
        change(id) {
            $0.bookmark = bookmark
            $0.name = url.lastPathComponent
            $0.isHidden = false
        }
    }

    func hide(_ id: UUID) { change(id) { $0.isHidden = true } }

    /// Forgets all folders and the permissions to open them. The folders themselves stay.
    func removeAll() {
        sources = []
        save()
    }

    // MARK: Reading

    func root(of id: UUID) async throws -> URL {
        guard let source = source(id) else { throw FolderError.forgotten }
        let (root, renewed) = try await FolderReader.open(source)
        if let renewed { change(id) { $0.bookmark = renewed } }
        return root
    }

    /// Makes a recording readable, also when it is still in the cloud.
    func open(_ location: FolderLocation, willDownload: @escaping @Sendable () async -> Void = {}) async throws -> LocalFile {
        let root = try await root(of: location.source)
        let url = try await FolderReader.prepare(location, in: root, willDownload: willDownload)
        return LocalFile(url: url, scope: root)
    }

    /// Remembers where listening in this folder stopped.
    func remember(_ track: Track) {
        guard let location = FolderLocation(track.url), let source = source(location.source), source.last != track else { return }
        change(source.id) { $0.last = track }
    }

    // MARK: Private

    private func change(_ id: UUID, _ edit: (inout FolderSource) -> Void) {
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        edit(&sources[index])
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(sources).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            message = String(localized: "Seznama map ni mogoče shraniti. Preveri prostor na napravi.")
        }
    }
}
