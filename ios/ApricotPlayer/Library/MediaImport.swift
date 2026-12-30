import Foundation
import UniformTypeIdentifiers

enum MediaImport {
    static func direct(_ input: String, name: String) -> Track? {
        guard let url = URL(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", let host = url.host()?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil,
              !["youtube.com", "youtu.be", "spotify.com"].contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { return nil }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = url.lastPathComponent
        return Track(title: title.isEmpty ? (fallback.isEmpty || fallback == "/" ? host : fallback) : title, url: url, subtitle: host)
    }

    static func copy(_ urls: [URL]) async throws -> [Track] {
        let manager = FileManager.default
        var results = [Track]()
        var created = [URL]()
        var completed = false
        defer {
            if !completed {
                for url in created { try? manager.removeItem(at: url) }
            }
        }
        let directory = URL.documentsDirectory.appending(path: "Media")
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        for source in urls {
            let access = source.startAccessingSecurityScopedResource()
            defer { if access { source.stopAccessingSecurityScopedResource() } }
            let items: [URL]
            if try source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
                guard let files = manager.enumerator(at: source, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { throw CocoaError(.fileReadNoPermission) }
                items = files.compactMap { $0 as? URL }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            } else { items = [source] }
            for item in items {
                try Task.checkCancellation()
                let values = try? item.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard values?.isRegularFile == true, values?.isSymbolicLink != true,
                      let type = UTType(filenameExtension: item.pathExtension), type.conforms(to: .audio) || type.conforms(to: .movie) else { continue }
                let destination: URL
                if item.standardizedFileURL.path.hasPrefix(URL.documentsDirectory.standardizedFileURL.path + "/") {
                    destination = item
                } else {
                    destination = directory.appending(component: UUID().uuidString + "." + item.pathExtension)
                    try manager.copyItem(at: item, to: destination)
                    created.append(destination)
                }
                results.append(Track(title: item.deletingPathExtension().lastPathComponent, url: destination, kind: .file,
                                     id: "local:" + destination.pathComponents.dropFirst(URL.documentsDirectory.pathComponents.count).joined(separator: "/")))
            }
        }
        completed = true
        return results
    }
}
