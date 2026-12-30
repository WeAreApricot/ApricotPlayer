import AVFoundation

/// The item that still sounds while the next one fades in. The player no longer reports anything about it.
@MainActor
final class OutgoingItem {
    let engine: AVPlayer
    /// The planned length of the fade.
    let seconds: Double
    var gain: Float = 1
    private let scopedURL: URL?

    init(engine: AVPlayer, scopedURL: URL?, seconds: Double) {
        self.engine = engine
        self.scopedURL = scopedURL
        self.seconds = seconds
    }

    func close() {
        engine.pause()
        engine.replaceCurrentItem(with: nil)
        scopedURL?.stopAccessingSecurityScopedResource()
    }
}
