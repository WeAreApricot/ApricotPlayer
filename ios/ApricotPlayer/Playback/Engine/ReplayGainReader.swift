import AVFoundation

/// Reads ReplayGain tags that the system exposes: ID3 in MP3, iTunes tags in M4A and Vorbis comments in FLAC.
enum ReplayGainReader {
    /// Files without tags, or with unreadable ones, give an empty value.
    static func tags(in asset: AVAsset) async -> ReplayGain {
        var tags = ReplayGain()
        for item in (try? await asset.load(.metadata)) ?? [] {
            // ID3 keeps the name in a separate field, because every such tag has the key TXXX.
            var name = item.key as? String ?? ""
            if name == "TXXX" || name == "TXX" {
                name = (try? await item.load(.extraAttributes))?[.info] as? String ?? ""
            }
            guard name.lowercased().contains("replaygain_"),
                  let text = try? await item.load(.stringValue) else { continue }
            tags.read(name: name, text: text)
        }
        return tags
    }
}
