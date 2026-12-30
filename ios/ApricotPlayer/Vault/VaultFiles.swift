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
            .compactMap(Self.info)
            .sorted { $0.title.name.localizedStandardCompare($1.title.name) == .orderedAscending }
    }

    func tracks(of saved: VaultSavedTitle) -> [Track] {
        saved.recordings.map { recording in
            // A film has the same identity as its stream, also when it came in a package.
            let isFilm = saved.sharesIdentity == true && saved.title.category == .movies && saved.recordings.count == 1
            return VaultPart(number: saved.id, member: isFilm || recording.member.isEmpty ? nil : recording.member).track(
                name: recording.name, title: saved.title, group: recording.group,
                url: folder(for: saved.id).appending(path: recording.file)
            )
        }
    }

    /// The downloaded file of a recording, also when a list still knows it only as a stream.
    func file(of part: VaultPart) -> URL? {
        let folder = folder(for: part.number)
        guard let saved = Self.info(in: folder),
              // A film that came in a package is still one recording.
              let recording = saved.recordings.first(where: { $0.member == part.member ?? "" })
                ?? (part.member == nil && saved.recordings.count == 1 ? saved.recordings.first : nil) else { return nil }
        let file = folder.appending(path: recording.file)
        return FileManager.default.isReadableFile(atPath: file.path(percentEncoded: false)) ? file : nil
    }

    private static func info(in folder: URL) -> VaultSavedTitle? {
        guard let data = try? Data(contentsOf: folder.appending(path: infoName)) else { return nil }
        return try? JSONDecoder().decode(VaultSavedTitle.self, from: data)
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
        try FileManager.default.removeItem(at: folder(for: title.id))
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
            let target = folder(for: title.id)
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
        let (playable, skipped) = try VaultPackage.audio(in: archive.entries)

        let total = playable.reduce(0) { $0 + $1.size }
        guard VaultLimits.hasSpace(for: Int64(total)) else { throw VaultError.notEnoughSpace }
        var done: UInt64 = 0
        var reported = 0.0
        var recordings: [VaultSavedTitle.Recording] = []
        for (index, entry) in playable.enumerated() {
            // Names on disk are made here, so a package can never choose its own path.
            let parts = entry.parts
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
        return VaultSavedTitle(title: title, recordings: recordings, skipped: skipped, sharesIdentity: true)
    }

    private func prepareRoot() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Titles can be downloaded again, so they do not belong in a backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = root
        try folder.setResourceValues(values)
    }

    private func folder(for number: VaultTitle.ID) -> URL {
        root.appending(path: "title-\(number)", directoryHint: .isDirectory)
    }

    // MARK: Names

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
