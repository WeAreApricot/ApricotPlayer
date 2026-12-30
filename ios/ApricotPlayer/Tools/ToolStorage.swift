import Foundation
import UniformTypeIdentifiers

/// Places results in the app's Documents folder without overwriting existing files.
enum ToolStorage {
    static var recordings: URL { folder("recordings", String(localized: "folder.recordings", defaultValue: "Posnetki")) }
    static var converted: URL { folder("converted", String(localized: "folder.converted", defaultValue: "Pretvorjeno")) }
    static var clips: URL { folder("clips", String(localized: "folder.clips", defaultValue: "Odlomki")) }
    static var processed: URL { folder("processed", String(localized: "folder.processed", defaultValue: "Obdelano")) }
    static var recordingDrafts: URL { .applicationSupportDirectory.appending(path: "RecordingDrafts", directoryHint: .isDirectory) }
    static var transcripts: URL { .applicationSupportDirectory.appending(path: "Transcripts", directoryHint: .isDirectory) }

    /// The Files app shows these folders, so they are named in the user's language. The first name
    /// stays, because the library finds its files by path even after the language changes.
    private static func folder(_ id: String, _ name: String) -> URL {
        let key = "folderName.\(id)"
        let name = UserDefaults.standard.string(forKey: key) ?? name
        UserDefaults.standard.set(name, forKey: key)
        return .documentsDirectory.appending(path: name, directoryHint: .isDirectory)
    }

    static func fileName(from title: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:").union(.controlCharacters).union(.newlines)
        var name = title.components(separatedBy: forbidden).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespaces))
        // File systems limit a name to 255 bytes. Leave room for a counter and an extension.
        while name.utf8.count > 200 { name.removeLast() }
        return name.isEmpty ? String(localized: "Posnetek") : name
    }

    static func availableURL(in directory: URL, title: String, fileExtension: String) -> URL {
        let name = fileName(from: title)
        var candidate = directory.appending(path: "\(name).\(fileExtension)", directoryHint: .notDirectory)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path(percentEncoded: false)) {
            candidate = directory.appending(path: "\(name) (\(number)).\(fileExtension)", directoryHint: .notDirectory)
            number += 1
        }
        return candidate
    }

    static func moveIntoPlace(_ file: URL, directory: URL, title: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = availableURL(in: directory, title: title, fileExtension: file.pathExtension)
        try FileManager.default.moveItem(at: file, to: destination)
        return destination
    }

    /// The id matches a file imported from Documents, so the library never lists it twice.
    static func track(at url: URL, subtitle: String, duration: Double?) -> Track {
        Track(
            title: url.deletingPathExtension().lastPathComponent,
            url: url,
            subtitle: subtitle,
            kind: .file,
            id: "local:" + url.pathComponents.dropFirst(URL.documentsDirectory.pathComponents.count).joined(separator: "/"),
            duration: duration
        )
    }

    /// Lists audio files below a picked folder. Call while its security scope is active.
    static func audioFiles(in folder: URL) throws -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentTypeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { throw AudioToolError.unreadable }

        var files: [URL] = []
        for case let file as URL in enumerator {
            try Task.checkCancellation()
            let values = try? file.resourceValues(forKeys: Set(keys))
            if values?.isRegularFile == true, values?.contentType?.conforms(to: .audio) == true {
                files.append(file)
            }
        }
        guard !files.isEmpty else { throw AudioToolError.noAudioFiles }
        return files.sorted {
            $0.path(percentEncoded: false).localizedStandardCompare($1.path(percentEncoded: false)) == .orderedAscending
        }
    }

    /// Mirrors a file's place inside the picked folder, so equal names from different albums stay apart.
    static func mirroredDirectory(for file: URL, in folder: URL, below root: URL) -> URL {
        let base = folder.resolvingSymlinksInPath().pathComponents
        let parent = file.resolvingSymlinksInPath().deletingLastPathComponent().pathComponents
        let nested = parent.starts(with: base) ? parent.dropFirst(base.count) : []
        return nested.reduce(root.appending(path: fileName(from: folder.lastPathComponent), directoryHint: .isDirectory)) {
            $0.appending(path: $1, directoryHint: .isDirectory)
        }
    }
}
