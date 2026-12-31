import UIKit

/// Lets a short sync finish after the app leaves the screen.
@MainActor
enum BackgroundWork {
    static func run(_ work: Task<Void, Never>) async {
        let identifier = UIApplication.shared.beginBackgroundTask(withName: "Drive sync") { work.cancel() }
        await work.value
        if identifier != .invalid { UIApplication.shared.endBackgroundTask(identifier) }
    }
}
