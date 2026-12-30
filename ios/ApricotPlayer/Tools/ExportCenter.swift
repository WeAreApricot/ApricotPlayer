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
            let (updates, continuation) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
            let watcher = Task {
                for await fraction in updates {
                    progress = (Double(index) + fraction) / Double(requests.count)
                }
            }
            defer {
                continuation.finish()
                watcher.cancel()
            }
            do {
                let url = try await AudioExporter.export(request) { continuation.yield($0) }
                let duration = try? await AudioExporter.duration(of: url)
                let track = ToolStorage.track(at: url, subtitle: request.subtitle, duration: duration)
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
        summary = Self.summary(completed: results.count, failed: failures.count, cancelled: cancelled)
        // Several open screens show this export. Announcing here says the result once.
        if !isCancelFocused { AccessibilityNotification.Announcement(summary).post() }
    }

    static func summary(completed: Int, failed: Int, cancelled: Bool) -> String {
        var parts = [cancelled ? String(localized: "Izvoz je preklican.") : String(localized: "Izvoz je končan.")]
        parts.append(String(localized: "Uspešno: \(ToolText.files(completed))."))
        if failed > 0 { parts.append(String(localized: "Neuspešno: \(ToolText.files(failed)).")) }
        return parts.joined(separator: " ")
    }
}
