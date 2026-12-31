import AVKit
import SwiftUI

/// System video view with full screen and Picture in Picture.
/// `VideoPlayer` would publish its own lock screen data and compete with `NowPlayingCenter`.
struct VideoSurface: UIViewControllerRepresentable {
    let engine: AVPlayer
    @Environment(Player.self) private var player

    func makeCoordinator() -> VideoCoordinator { VideoCoordinator(player: player) }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = engine
        controller.updatesNowPlayingInfoCenter = false
        controller.allowsPictureInPicturePlayback = true
        controller.delegate = context.coordinator
        // Speed is set in one place only, by the player.
        controller.speeds = []
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== engine { controller.player = engine }
        controller.canStartPictureInPictureAutomaticallyFromInline = player.preferences.startsPictureInPicture
    }

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: VideoCoordinator) {
        coordinator.surfaceClosed(controller)
    }
}
