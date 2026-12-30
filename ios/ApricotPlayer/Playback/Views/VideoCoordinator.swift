import AVKit

/// Keeps Picture in Picture running after the player screen closes and opens the screen again on request.
@MainActor
final class VideoCoordinator: NSObject, @MainActor AVPlayerViewControllerDelegate {
    private let player: Player
    private var isClosed = false

    init(player: Player) { self.player = player }

    func surfaceClosed(_ controller: AVPlayerViewController) {
        isClosed = true
        // Sound continues after the player screen closes. The small window needs its controller until it closes.
        if player.pictureInPicture !== controller { controller.player = nil }
    }

    func playerViewControllerWillStartPictureInPicture(_ controller: AVPlayerViewController) {
        player.pictureInPicture = controller
        player.pictureInPictureDelegate = self
    }

    func playerViewController(_ controller: AVPlayerViewController, failedToStartPictureInPictureWithError error: any Error) {
        release(controller)
    }

    func playerViewControllerDidStopPictureInPicture(_ controller: AVPlayerViewController) {
        release(controller)
    }

    func playerViewController(
        _ controller: AVPlayerViewController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        if isClosed { player.requestPresentation() }
        completionHandler(true)
    }

    private func release(_ controller: AVPlayerViewController) {
        guard player.pictureInPicture === controller else { return }
        if isClosed { controller.player = nil }
        player.pictureInPicture = nil
        player.pictureInPictureDelegate = nil
    }
}
