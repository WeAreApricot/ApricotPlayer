import Foundation
import Observation
import SwiftUI

/// Runs one export at a time. It is shared, so leaving a screen neither hides nor orphans the work.
@MainActor
@Observable
final class ExportCenter {
    static let shared = ExportCenter()

    private(set) var isRunning = false
    private(set) var progress = 0.0
    private(set) var currentTitle = ""
    private(set) var results: [Track] = []
    private(set) var failures: [ExportFailure] = []
    private(set) var summary = ""
    /// Moving focus from the cancel button to the summary already reads the result aloud.
    @ObservationIgnored var isCancelFocused = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var background: ContinuedWork?
    @ObservationIgnored private var wasExpired = false

    /// `prepare` finds the files to export, which for a folder can take a while.
    func start(
        library: Library,
        prepare: @escaping @Sendable () async throws -> [ExportRequest]
    ) {
        guard !isRunning else { return }
        isRunning = true
        progress = 0
        currentTitle = ""
        results = []
        failures = []
        summary = ""
        wasExpired = false
        background = ContinuedWork(title: String(localized: "Izvoz zvoka")) { [weak self] in
            self?.wasExpired = true
            self?.cancel()
        }
        task = Task {
            do {
                let requests = try await prepare()
                try await run(requests, library: library)
                finish(cancelled: false)
            } catch is CancellationError {
                finish(cancelled: true)
            } catch {
                failures.append(ExportFailure(title: String(localized: "Priprava"), message: error.localizedDescription))
                finish(cancelled: false)
            }
        }
    }

    func cancel() {
        task?.cancel()
    }

    private func run(_ requests: [ExportRequest], library: Library) async throws {
        for (index, request) in requests.enumerated() {
            try Task.checkCancellation()
            currentTitle = request.title
            background?.report(Double(index) / Double(requests.count), subtitle: request.title)
            let (updates, continuation) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
            let watcher = Task {
                for await fraction in updates {
                    progress = (Double(index) + fraction) / Double(requests.count)
                    background?.report(progress)
                }
            }
            defer {
                continuation.finish()
                watcher.cancel()
            }
            do {
                let url = try await AudioExporter.export(request.resolved(in: library)) { continuation.yield($0) }
                let metadata = await MediaMetadata.read(url)
                let duration = try? await AudioExporter.duration(of: url)
                var track = ToolStorage.track(at: url, subtitle: request.subtitle, duration: duration ?? metadata.duration)
                track.tags = metadata.tags
                track.artwork = metadata.cover.flatMap { CoverStore.save($0) }
                library.add(track)
                results.append(track)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failures.append(ExportFailure(title: request.title, message: error.localizedDescription))
            }
        }
    }

    private func finish(cancelled: Bool) {
        isRunning = false
        progress = 0
        currentTitle = ""
        task = nil
        background?.end(success: !cancelled)
        background = nil
        summary = Self.summary(completed: results.count, failed: failures.count, cancelled: cancelled, expired: wasExpired)
        // Several open screens show this export. Announcing here says the result once.
        if !isCancelFocused { AccessibilityNotification.Announcement(summary).post() }
    }

    static func summary(completed: Int, failed: Int, cancelled: Bool, expired: Bool = false) -> String {
        var parts = [
            expired ? String(localized: "iOS je ustavil izvoz v ozadju. Odpri ApricotPlayer in ga začni znova.")
                : cancelled ? String(localized: "Izvoz je preklican.") : String(localized: "Izvoz je končan.")
        ]
        parts.append(String(localized: "Uspešno: \(ToolText.files(completed))."))
        if failed > 0 { parts.append(String(localized: "Neuspešno: \(ToolText.files(failed)).")) }
        return parts.joined(separator: " ")
    }
}
