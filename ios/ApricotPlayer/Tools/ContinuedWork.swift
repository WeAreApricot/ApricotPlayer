import BackgroundTasks
import UIKit

/// Lets long work started by the listener go on after the app leaves the screen. The system shows its progress
/// and may stop it, which calls `onExpiry`.
@MainActor
final class ContinuedWork {
    private static let prefix = (Bundle.main.bundleIdentifier ?? "") + ".work."

    private let title: String
    private let onExpiry: () -> Void
    private var subtitle: String
    private var fraction = 0.0
    private var isEnded = false
    private var task: BGContinuedProcessingTask?
    /// Covers the time before the system accepts the work, and devices where it does not.
    private var shortTime = UIBackgroundTaskIdentifier.invalid

    init(title: String, subtitle: String = "", onExpiry: @escaping () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.onExpiry = onExpiry
        shortTime = UIApplication.shared.beginBackgroundTask(withName: "Work") { [weak self] in
            MainActor.assumeIsolated { self?.shortTimeEnded() }
        }
        request()
    }

    func report(_ fraction: Double, subtitle: String? = nil) {
        self.fraction = min(max(fraction, 0), 1)
        task?.progress.completedUnitCount = Int64(self.fraction * 1_000)
        guard let subtitle, subtitle != self.subtitle else { return }
        self.subtitle = subtitle
        task?.updateTitle(title, subtitle: subtitle)
    }

    func end(success: Bool = true) {
        guard !isEnded else { return }
        isEnded = true
        task?.setTaskCompleted(success: success)
        task = nil
        endShortTime()
    }

    private func request() {
        // Every piece of work has its own name, because a handler can be registered only once.
        let identifier = Self.prefix + UUID().uuidString
        let isRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { [weak self] task in
            nonisolated(unsafe) let task = task
            MainActor.assumeIsolated {
                guard let self, let task = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self.attach(task)
            }
        }
        guard isRegistered else { return }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: title, subtitle: subtitle)
        // Work that has to wait in a queue is already running here.
        request.strategy = .fail
        try? BGTaskScheduler.shared.submit(request)
    }

    private func attach(_ task: BGContinuedProcessingTask) {
        guard !isEnded else {
            task.setTaskCompleted(success: true)
            return
        }
        self.task = task
        task.progress.totalUnitCount = 1_000
        task.progress.completedUnitCount = Int64(fraction * 1_000)
        task.updateTitle(title, subtitle: subtitle)
        task.expirationHandler = { [weak self] in
            Task { @MainActor in self?.expired() }
        }
        endShortTime()
    }

    private func shortTimeEnded() {
        if task == nil { expired() } else { endShortTime() }
    }

    private func expired() {
        guard !isEnded else { return }
        onExpiry()
        end(success: false)
    }

    private func endShortTime() {
        guard shortTime != .invalid else { return }
        UIApplication.shared.endBackgroundTask(shortTime)
        shortTime = .invalid
    }
}
