import AVFoundation

/// Receives timed stream titles and subtitle text from the current item.
final class PlaybackOutputs: NSObject, AVPlayerItemMetadataOutputPushDelegate, AVPlayerItemLegibleOutputPushDelegate {
    @MainActor var onStreamTitle: ((String) -> Void)?
    @MainActor var onSubtitle: ((String) -> Void)?
    @MainActor private var legibleOutput: AVPlayerItemLegibleOutput?

    @MainActor
    func attach(to item: AVPlayerItem, readsSubtitles: Bool) {
        let metadata = AVPlayerItemMetadataOutput(identifiers: nil)
        metadata.setDelegate(self, queue: .main)
        item.add(metadata)
        legibleOutput = nil
        setReadsSubtitles(readsSubtitles, for: item)
    }

    @MainActor
    func setReadsSubtitles(_ reads: Bool, for item: AVPlayerItem) {
        if reads, legibleOutput == nil {
            let output = AVPlayerItemLegibleOutput()
            output.setDelegate(self, queue: .main)
            item.add(output)
            legibleOutput = output
        } else if !reads, let output = legibleOutput {
            item.remove(output)
            legibleOutput = nil
        }
    }

    nonisolated func metadataOutput(
        _ output: AVPlayerItemMetadataOutput,
        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
        from track: AVPlayerItemTrack?
    ) {
        let titles: [AVMetadataIdentifier] = [.icyMetadataStreamTitle, .commonIdentifierTitle, .id3MetadataTitleDescription]
        let found = groups.last?.items.first { item in item.identifier.map(titles.contains) ?? false }
        guard let found else { return }
        // Immutable once delivered, and only read afterwards.
        nonisolated(unsafe) let item = found
        Task { @MainActor in
            guard let title = try? await item.load(.stringValue) else { return }
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { onStreamTitle?(trimmed) }
        }
    }

    nonisolated func legibleOutput(
        _ output: AVPlayerItemLegibleOutput,
        didOutputAttributedStrings strings: [NSAttributedString],
        nativeSampleBuffers nativeSamples: [Any],
        forItemTime itemTime: CMTime
    ) {
        let text = strings.map(\.string).joined(separator: " ")
        Task { @MainActor in onSubtitle?(text) }
    }
}
