import AVFoundation
import Foundation

enum DownloadValidator {
    @concurrent
    static func validate(_ url: URL, as medium: DownloadMedium) async -> DownloadValidation {
        let asset = AVURLAsset(url: url)
        if medium == .hls {
            guard asset.assetCache?.isPlayableOffline == true else { return .invalid }
            return .playable(byteCount: DownloadFiles.size(of: url))
        }
        guard let header = try? DownloadFiles.header(of: url) else { return .invalid }
        switch DownloadFileType(header: header, url: url) {
        case .hlsPlaylist: return .hlsPlaylist
        case .notMedia: return .invalid
        case .media: break
        }
        // Error pages, damaged files and unsupported codecs must not appear as saved audio.
        guard let (isPlayable, tracks) = try? await asset.load(.isPlayable, .tracks),
              isPlayable, tracks.contains(where: { $0.mediaType == .audio || $0.mediaType == .video })
        else { return .invalid }
        return .playable(byteCount: DownloadFiles.size(of: url))
    }
}
