import AVFoundation

/// Reads the tempo tag: TBPM in ID3, tmpo in M4A and BPM in Vorbis comments.
enum TempoTag {
    static func read(_ asset: AVAsset) async -> Double? {
        for item in (try? await asset.load(.metadata)) ?? [] {
            var name = item.key as? String ?? ""
            // ID3 keeps the name of a free tag in a separate field.
            if name == "TXXX" || name == "TXX" {
                name = (try? await item.load(.extraAttributes))?[.info] as? String ?? ""
            }
            let isTempo = item.identifier == .iTunesMetadataBeatsPerMin || item.identifier == .id3MetadataBeatsPerMinute
                || ["bpm", "tbpm", "tbp", "tempo"].contains(name.lowercased())
            guard isTempo else { continue }
            if let number = (try? await item.load(.numberValue))?.doubleValue, let bpm = valid(number) { return bpm }
            if let text = try? await item.load(.stringValue), let bpm = parse(text) { return bpm }
        }
        return nil
    }

    static func parse(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacing(",", with: ".")).flatMap(valid)
    }

    /// Many programs write zero for an unknown tempo.
    private static func valid(_ bpm: Double) -> Double? {
        (30.0...300.0).contains(bpm) ? bpm : nil
    }
}
