import Foundation

/// Downloaded AudioVault titles in the app's Documents folder, where `Library` finds local files after an app update.
/// Each title has its own folder, which appears only when it is complete.
struct VaultFiles: Sendable {
    static let folderName = "AudioVault"

    let root: URL

    init(root: URL = URL.documentsDirectory.appending(path: folderName, directoryHint: .isDirectory)) {
        self.root = root
    }

    private static let infoName = "info.json"
    private static let partialPrefix = ".partial-"

    // MARK: Reading

    func savedTitles() -> [VaultSavedTitle] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders
            .filter { $0.lastPathComponent.hasPrefix(".") == false }
            .compactMap { folder in
                guard let data = try? Data(contentsOf: folder.appending(path: Self.infoName)) else { return nil }
                return try? JSONDecoder().decode(VaultSavedTitle.self, from: data)
            }
            .sorted { $0.title.name.localizedStandardCompare($1.title.name) == .orderedAscending }
    }

    func tracks(of saved: VaultSavedTitle) -> [Track] {
        saved.recordings.map { recording in
            let isPart = recording.member.isEmpty == false
            let details = isPart ? [saved.title.name, recording.group] : [Self.folderName]
            return Track(
                title: recording.name,
                url: folder(for: saved.title).appending(path: recording.file),
                subtitle: details.filter { $0.isEmpty == false }.joined(separator: ", "),
                kind: .audioVault,
                id: isPart ? "audiovault:\(saved.id):\(recording.member)" : "audiovault:\(saved.id)"
            )
        }
    }

    // MARK: Changes

    /// Removes folders left by an interrupted download.
    func removePartial() {
        let items = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for item in items where item.lastPathComponent.hasPrefix(Self.partialPrefix) {
            try? FileManager.default.removeItem(at: item)
        }
    }

    func delete(_ title: VaultTitle) throws {
        try FileManager.default.removeItem(at: folder(for: title))
    }

    /// Checks and stores a download. It always removes the temporary payload.
    @concurrent
    func install(
        _ payload: VaultClient.Payload,
        as title: VaultTitle,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> VaultSavedTitle {
        let manager = FileManager.default
        defer { try? manager.removeItem(at: payload.file) }
        try prepareRoot()
        let partial = root.appending(path: Self.partialPrefix + UUID().uuidString, directoryHint: .isDirectory)
        try manager.createDirectory(at: partial, withIntermediateDirectories: true)
        do {
            let saved = if VaultArchive.isArchive(payload.file) {
                try unpack(payload.file, title: title, into: partial, progress: progress)
            } else {
                try store(payload, title: title, into: partial)
            }
            try JSONEncoder().encode(saved).write(to: partial.appending(path: Self.infoName), options: .atomic)
            try Task.checkCancellation()
            let target = folder(for: title)
            if manager.fileExists(atPath: target.path) { try manager.removeItem(at: target) }
            try manager.moveItem(at: partial, to: target)
            return saved
        } catch {
            try? manager.removeItem(at: partial)
            throw error
        }
    }

    private func store(_ payload: VaultClient.Payload, title: VaultTitle, into folder: URL) throws -> VaultSavedTitle {
        guard let fileExtension = VaultAudioFormat.fileExtension(name: payload.suggestedName, contentType: payload.contentType) else {
            throw VaultError.notAudio
        }
        guard VaultAudioFormat.isPlayable(fileExtension) else { throw VaultError.unsupportedAudio }
        let file = "\(Self.safeName(title.name)).\(fileExtension)"
        try FileManager.default.moveItem(at: payload.file, to: folder.appending(path: file))
        return VaultSavedTitle(title: title, recordings: [.init(member: "", name: title.name, group: "", file: file)])
    }

    private func unpack(
        _ file: URL,
        title: VaultTitle,
        into folder: URL,
        progress: (Double) -> Void
    ) throws -> VaultSavedTitle {
        let archive = try VaultArchive(file)
        let audio = archive.entries
            .filter { $0.isFolder == false && VaultAudioFormat.isAudio(Self.parts($0.name).fileExtension) }
            .filter { $0.name.hasPrefix("__MACOSX/") == false }
            .sorted { Self.isOrdered($0.name, $1.name) }
        guard audio.isEmpty == false else { throw VaultError.noEpisodes }
        let playable = audio.filter { VaultAudioFormat.isPlayable(Self.parts($0.name).fileExtension) }
        guard playable.isEmpty == false else { throw VaultError.unsupportedAudio }

        let total = playable.reduce(0) { $0 + $1.size }
        guard VaultLimits.hasSpace(for: Int64(total)) else { throw VaultError.notEnoughSpace }
        var done: UInt64 = 0
        var reported = 0.0
        var recordings: [VaultSavedTitle.Recording] = []
        for (index, entry) in playable.enumerated() {
            // Names on disk are made here, so a package can never choose its own path.
            let parts = Self.parts(entry.name)
            let number = (index + 1).formatted(.number.precision(.integerLength(4...)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
            let name = "\(number) - \(Self.safeName(parts.stem)).\(parts.fileExtension)"
            try archive.extract(entry, to: folder.appending(path: name)) { count in
                done += count
                let fraction = total > 0 ? Double(done) / Double(total) : 1
                if fraction - reported >= 0.01 || fraction >= 1 {
                    reported = fraction
                    progress(min(fraction, 1))
                }
            }
            recordings.append(.init(member: entry.name, name: parts.stem, group: parts.group, file: name))
        }
        return VaultSavedTitle(title: title, recordings: recordings, skipped: audio.count - playable.count)
    }

    private func prepareRoot() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Titles can be downloaded again, so they do not belong in a backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = root
        try folder.setResourceValues(values)
    }

    private func folder(for title: VaultTitle) -> URL {
        root.appending(path: "title-\(title.number)", directoryHint: .isDirectory)
    }

    // MARK: Names

    private static func isOrdered(_ first: String, _ second: String) -> Bool {
        first.compare(second, options: [.numeric, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")) == .orderedAscending
    }

    private static func parts(_ member: String) -> (group: String, stem: String, fileExtension: String) {
        var folders = member.replacing("\\", with: "/").split(separator: "/").map(String.init)
        let name = (folders.popLast() ?? "") as NSString
        return (folders.last ?? "", name.deletingPathExtension, name.pathExtension.lowercased())
    }

    static func safeName(_ value: String) -> String {
        let cleaned = String(value.map { character in
            "<>:\"/\\|?*".contains(character) || character.unicodeScalars.contains { $0.properties.generalCategory == .control }
                ? " " : character
        })
        .split(separator: " ")
        .joined(separator: " ")
        .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        // A file name can hold 255 bytes, and some letters need several.
        var name = ""
        for character in cleaned {
            guard name.utf8.count + character.utf8.count <= 180 else { break }
            name.append(character)
        }
        return name.isEmpty ? "AudioVault" : name
    }
}
