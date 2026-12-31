import AVFoundation

extension Track {
    /// A file in a chosen folder, or a part of a file, takes more steps to open than an address.
    var needsPreparedFile: Bool { segment != nil || FolderLocation(url) != nil }
}

extension Player {
    /// Opens a recording from a chosen folder or one track of a CUE sheet.
    func prepareFile(_ track: Track) {
        let generation = generation
        prepareTask = Task { [self] in
            do {
                let file = try await LocalAudio.open(track, library: library) { [weak self] in
                    await self?.announceDownload(of: generation)
                }
                try Task.checkCancellation()
                guard generation == self.generation else { return }
                // Closed together with the item, exactly once.
                let root = file.scope ?? file.url
                if root.startAccessingSecurityScopedResource() { scopedURL = root }
                let asset = try await Self.asset(for: file)
                guard !Task.isCancelled, generation == self.generation else { return }
                FolderStore.shared.remember(track)
                openAsset(asset, isLocal: true)
            } catch {
                guard !Task.isCancelled, generation == self.generation else { return }
                fail(text: error.localizedDescription)
            }
        }
    }

    /// A long wait is worth one sentence. A file that is already here stays quiet.
    private func announceDownload(of generation: Int) {
        guard generation == self.generation, isPlaying else { return }
        announce(String(localized: "Datoteka se najprej prenese na iPhone."))
    }

    /// A part of a file gets its own timeline from zero, so positions, bookmarks and the lock screen need no conversion.
    static func asset(for file: LocalFile) async throws -> AVAsset {
        let source = AVURLAsset(url: file.url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let segment = file.segment else { return source }
        let length = try await source.load(.duration)
        let start = CMTime(seconds: segment.start, preferredTimescale: 44_100)
        let end = segment.end.map { CMTimeMinimum(CMTime(seconds: $0, preferredTimescale: 44_100), length) } ?? length
        guard end > start else { throw AudioToolError.invalidRange }
        let composition = AVMutableComposition()
        for track in try await source.loadTracks(withMediaType: .audio) {
            let copy = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            try copy?.insertTimeRange(CMTimeRange(start: start, end: end), of: track, at: .zero)
        }
        return composition
    }
}
