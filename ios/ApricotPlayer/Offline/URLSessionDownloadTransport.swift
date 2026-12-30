import AVFoundation
import Foundation

@MainActor
final class URLSessionDownloadTransport: DownloadTransport {
    // These identifiers must stay the same, or running downloads are lost after an update.
    private static let prefix = Bundle.main.bundleIdentifier ?? "ApricotPlayer"
    static let fileSessionIdentifier = "\(prefix).downloads.files"
    static let hlsSessionIdentifier = "\(prefix).downloads.hls"

    let events: AsyncStream<DownloadEvent>
    private let continuation: AsyncStream<DownloadEvent>.Continuation
    private let delegate: DownloadSessionDelegate
    private let fileSession: URLSession
    private var hlsObservations: [UUID: NSKeyValueObservation] = [:]
    private lazy var hlsSession = AVAssetDownloadURLSession(
        configuration: Self.backgroundConfiguration(identifier: Self.hlsSessionIdentifier),
        assetDownloadDelegate: delegate, delegateQueue: nil
    )

    init(files: DownloadFiles, fileConfiguration: URLSessionConfiguration? = nil) {
        (events, continuation) = AsyncStream.makeStream()
        delegate = DownloadSessionDelegate(files: files, continuation: continuation)
        fileSession = URLSession(
            configuration: fileConfiguration ?? Self.backgroundConfiguration(identifier: Self.fileSessionIdentifier),
            delegate: delegate, delegateQueue: nil
        )
    }

    private static func backgroundConfiguration(identifier: String) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        return configuration
    }

    func answerLogins(with source: @escaping DownloadLoginSource) { delegate.answerLogins(with: source) }

    func start(_ request: DownloadRequest) {
        switch request.medium {
        case .file:
            let task = if let resumeData = request.resumeData, Self.isUsable(resumeData) {
                fileSession.downloadTask(withResumeData: resumeData)
            } else {
                fileSession.downloadTask(with: Self.urlRequest(for: request))
            }
            task.taskDescription = request.token.uuidString
            task.resume()
        case .hls:
            #if targetEnvironment(simulator)
            continuation.yield(.failed(token: request.token, .hlsUnavailable, resumeData: nil))
            #else
            let configuration = AVAssetDownloadConfiguration(
                asset: AVURLAsset(url: request.url, options: [AVURLAssetAllowsCellularAccessKey: request.allowsCellular]),
                title: request.title
            )
            let task = hlsSession.makeAssetDownloadTask(downloadConfiguration: configuration)
            task.taskDescription = request.token.uuidString
            observe(task, token: request.token)
            task.resume()
            #endif
        }
    }

    private static func urlRequest(for request: DownloadRequest) -> URLRequest {
        var result = URLRequest(url: request.url)
        result.allowsCellularAccess = request.allowsCellular
        if let authorization = request.authorization { result.setValue(authorization, forHTTPHeaderField: "Authorization") }
        return result
    }

    /// CFNetwork raises an exception that Swift cannot catch when resume data is not a dictionary.
    private static func isUsable(_ resumeData: Data) -> Bool {
        let content = try? PropertyListSerialization.propertyList(from: resumeData, format: nil) as? [String: Any]
        return content?.isEmpty == false
    }

    func cancel(_ token: UUID) async -> Data? {
        for task in await fileSession.allTasks where task.downloadToken == token {
            if let task = task as? URLSessionDownloadTask { return await task.cancelByProducingResumeData() }
            task.cancel()
        }
        if hlsObservations.removeValue(forKey: token) != nil {
            for task in await hlsSession.allTasks where task.downloadToken == token { task.cancel() }
        }
        return nil
    }

    func activeTokens(includingHLS: Bool) async -> Set<UUID> {
        var tokens = Set(await fileSession.allTasks.compactMap(\.downloadToken))
        #if !targetEnvironment(simulator)
        if includingHLS {
            for task in await hlsSession.allTasks {
                guard let token = task.downloadToken else { continue }
                observe(task, token: token)
                tokens.insert(token)
            }
        }
        #endif
        return tokens
    }

    func reconnect(identifier: String) -> Bool {
        switch identifier {
        case Self.fileSessionIdentifier: return true
        case Self.hlsSessionIdentifier:
            _ = hlsSession
            return true
        default: return false
        }
    }

    private func observe(_ task: URLSessionTask, token: UUID) {
        hlsObservations[token] = task.progress.observe(\.fractionCompleted) { [delegate] progress, _ in
            delegate.reportProgress(DownloadProgress(fraction: progress.fractionCompleted), for: token)
        }
    }
}
