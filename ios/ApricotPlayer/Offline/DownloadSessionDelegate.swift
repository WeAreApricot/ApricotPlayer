import AVFoundation
import Foundation
import Synchronization

/// Turns session callbacks into ordered events. Callbacks arrive on the session's serial queue.
final class DownloadSessionDelegate: NSObject, URLSessionDownloadDelegate, AVAssetDownloadDelegate, Sendable {
    private let files: DownloadFiles
    private let continuation: AsyncStream<DownloadEvent>.Continuation
    private let lastProgress = Mutex<[UUID: ContinuousClock.Instant]>([:])
    private let logins = Mutex<DownloadLoginSource?>(nil)

    init(files: DownloadFiles, continuation: AsyncStream<DownloadEvent>.Continuation) {
        self.files = files
        self.continuation = continuation
    }

    /// Twice a second is enough for the interface and keeps the event buffer small.
    func reportProgress(_ progress: DownloadProgress, for token: UUID) {
        let now = ContinuousClock.now
        let isDue = lastProgress.withLock { times in
            if let last = times[token], now - last < .milliseconds(500) { return false }
            times[token] = now
            return true
        }
        if isDue { continuation.yield(.progress(token: token, progress)) }
    }

    // MARK: Logins

    func answerLogins(with source: @escaping DownloadLoginSource) { logins.withLock { $0 = source } }

    /// Every part of an HLS recording asks. The session remembers the answer for that server, so the app is not woken for each.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge
    ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard let token = task.downloadToken, let source = logins.withLock({ $0 }), let known = await source(token),
              let credential = known.login.credential(
                  for: challenge.protectionSpace, origin: known.origin,
                  // A remembered login of another podcast, or an old password, does not count as a refusal of this one.
                  failures: known.login.matches(challenge.proposedCredential) ? challenge.previousFailureCount : 0,
                  persistence: .forSession
              ), challenge.previousFailureCount < 3 else { return (.performDefaultHandling, nil) }
        return (.useCredential, credential)
    }

    // MARK: Files

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        guard let token = downloadTask.downloadToken else { return }
        reportProgress(DownloadProgress(received: totalBytesWritten, expected: totalBytesExpectedToWrite), for: token)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let token = downloadTask.downloadToken else { return }
        let response = downloadTask.response
        if let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) == false {
            continuation.yield(.failed(token: token, DownloadFailure(statusCode: status), resumeData: nil))
            return
        }
        // Background sessions follow redirects on their own, so the final address is checked here.
        if let final = response?.url, DownloadPolicy.permits(final) == false {
            continuation.yield(.failed(token: token, .unsupportedSource, resumeData: nil))
            return
        }
        do {
            let file = try files.stage(
                location, token: token, mimeType: response?.mimeType, source: downloadTask.originalRequest?.url
            )
            continuation.yield(.staged(token: token, file))
        } catch {
            continuation.yield(.failed(token: token, DownloadFailure(error), resumeData: nil))
        }
    }

    // MARK: HLS

    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, willDownloadTo location: URL) {
        guard let token = assetDownloadTask.downloadToken,
              let path = DownloadFiles.homeRelativePath(of: location) else { return }
        continuation.yield(.assetLocation(token: token, path: path))
    }

    // MARK: Completion

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let token = task.downloadToken else { return }
        lastProgress.withLock { $0[token] = nil }
        if let error {
            let resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
            continuation.yield(.failed(token: token, DownloadFailure(error), resumeData: resumeData))
        } else if task is AVAssetDownloadTask {
            continuation.yield(.assetFinished(token: token))
        }
        // A file task without an error has already reported its result in `didFinishDownloadingTo`.
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        guard let identifier = session.configuration.identifier else { return }
        continuation.yield(.backgroundEventsFinished(identifier: identifier))
    }
}
