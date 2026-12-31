import AVFoundation
import Speech

/// Recognizes the speech of a local file on the device.
enum Transcriber {
    /// Calls `receive` with every finished piece, in times of the recording. `from` continues earlier work.
    @concurrent
    static func run(
        _ file: LocalFile, language: Locale, from: Double,
        receive: @escaping @Sendable ([SpokenWord]) async -> Void
    ) async throws {
        try await file.withAccess {
            let workspace = URL.temporaryDirectory.appending(path: "ApricotSpeech-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: workspace) }
            let url = try await AudioExporter.readableAudio(file.url, workspace: workspace).url

            let speech = try await SpeechModule.make(for: language)
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [speech.module]) else {
                throw TranscriptionError.modelMissing
            }
            let range = (file.segment ?? MediaSegment(start: 0)).range(from: from, to: nil)
            let audio = SpeechAudio(url: url, start: range.start, end: range.end, format: format)
            let analyzer = SpeechAnalyzer(modules: [speech.module], options: .init(priority: .utility, modelRetention: .whileInUse))

            try await withTaskCancellationHandler {
                async let results: Void = speech.forEachResult { words in
                    await receive(words.map { SpokenWord(text: $0.text, start: $0.start + from, end: $0.end + from) })
                }
                do {
                    if let last = try await analyzer.analyzeSequence(audio) {
                        try await analyzer.finalizeAndFinish(through: last)
                    } else {
                        await analyzer.cancelAndFinishNow()
                    }
                } catch {
                    // The results end only when the analyzer does.
                    await analyzer.cancelAndFinishNow()
                    throw error
                }
                try await results
            } onCancel: {
                Task { await analyzer.cancelAndFinishNow() }
            }
            try Task.checkCancellation()
        }
    }

    static func isModelInstalled(for language: Locale) async throws -> Bool {
        let speech = try await SpeechModule.make(for: language)
        return await AssetInventory.status(forModules: [speech.module]) == .installed
    }

    /// Downloads the model from Apple. The recording stays on the device.
    @concurrent
    static func installModel(for language: Locale, progress: @escaping @Sendable (Double) async -> Void) async throws {
        let speech = try await SpeechModule.make(for: language)
        let reserved = await AssetInventory.reservedLocales
        // An app may hold only a few languages. The oldest one makes room.
        if reserved.count >= AssetInventory.maximumReservedLocales, !reserved.contains(where: { $0.identifier(.bcp47) == language.identifier(.bcp47) }),
           let oldest = reserved.first {
            await AssetInventory.release(reservedLocale: oldest)
        }
        guard let request = try await AssetInventory.assetInstallationRequest(supporting: [speech.module]) else { return }
        let watcher = Task {
            while !Task.isCancelled {
                await progress(request.progress.fractionCompleted)
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        defer { watcher.cancel() }
        try await withTaskCancellationHandler {
            try await request.downloadAndInstall()
        } onCancel: {
            request.progress.cancel()
        }
        try Task.checkCancellation()
        guard await AssetInventory.status(forModules: [speech.module]) == .installed else { throw TranscriptionError.modelMissing }
    }
}
