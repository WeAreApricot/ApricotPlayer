import Foundation
import Synchronization

/// Reports the progress of one download and stops it when it cannot fit on the device.
final class VaultDownloadObserver: VaultRedirectPolicy, @unchecked Sendable {
    // Unchecked because NSObject subclasses cannot prove it. All mutable state is inside the mutex.
    private struct State {
        var observation: NSKeyValueObservation?
        var task: URLSessionDownloadTask?
        var isInterrupted = false
        var failure: VaultError?
        var reported: Int64 = 0
        var hasCheckedSize = false
    }

    private static let reportStep: Int64 = 1_000_000
    private let state = Mutex(State())
    private let progress: @Sendable (Int64, Int64) -> Void

    var hasAnswer: Bool { state.withLock { $0.task?.response != nil } }
    var failure: VaultError? { state.withLock { $0.failure } }

    init(progress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.progress = progress
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        let observation = task.observe(\.countOfBytesReceived) { [weak self] task, _ in
            self?.update(task)
        }
        let isInterrupted = state.withLock { state in
            state.observation = observation
            state.task = task as? URLSessionDownloadTask
            return state.isInterrupted
        }
        if isInterrupted { task.cancel() }
    }

    /// Stops the transfer and keeps what is already here. The data to continue arrives with the error.
    func interrupt() {
        let task = state.withLock { state in
            state.isInterrupted = true
            return state.task
        }
        task?.cancel { _ in }
    }

    private func update(_ task: URLSessionTask) {
        let received = task.countOfBytesReceived
        let expected = task.countOfBytesExpectedToReceive
        let (shouldReport, shouldCheck) = state.withLock { state in
            let shouldCheck = state.hasCheckedSize == false
            state.hasCheckedSize = true
            let shouldReport = received - state.reported >= Self.reportStep || received == expected
            if shouldReport { state.reported = received }
            return (shouldReport, shouldCheck)
        }
        if max(received, expected) > VaultLimits.download {
            stop(task, .tooLarge)
        } else if shouldCheck, expected > 0, VaultLimits.hasSpace(for: expected) == false {
            stop(task, .notEnoughSpace)
        } else if shouldReport {
            progress(received, expected)
        }
    }

    private func stop(_ task: URLSessionTask, _ failure: VaultError) {
        state.withLock { $0.failure = failure }
        task.cancel()
    }
}
