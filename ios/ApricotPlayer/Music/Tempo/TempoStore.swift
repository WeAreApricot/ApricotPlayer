import CryptoKit
import Foundation
import Observation

/// Remembers measured and chosen tempos. A file that cannot be read is never overwritten.
@MainActor @Observable
final class TempoStore {
    static let shared = TempoStore()

    private static let atOnce = 3

    /// By the hash of the track id, because an id can be an address.
    private var records: [String: TempoRecord] = [:]
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var canWrite = true

    init(file: URL = .applicationSupportDirectory.appending(path: "tempo-v1.json")) {
        self.file = file
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
        do {
            records = try JSONDecoder().decode([String: TempoRecord].self, from: Data(contentsOf: file))
        } catch {
            canWrite = false
        }
    }

    func tempo(for trackID: Track.ID) -> SongTempo? { records[Self.key(trackID)]?.tempo }

    func hasChosenTempo(_ trackID: Track.ID) -> Bool { records[Self.key(trackID)]?.chosen != nil }

    func choices(for trackID: Track.ID) -> [TempoChoice] {
        let record = records[Self.key(trackID)] ?? TempoRecord()
        return TempoRules.choices(record.sections, named: record.named, now: record.tempo?.bpm)
    }

    /// Keeps the tempo the listener chose; `nil` returns to the measured one.
    /// `false` when it could not be saved; the tempo then stays as it was.
    @discardableResult
    func choose(_ bpm: Double?, for trackID: Track.ID) -> Bool {
        let key = Self.key(trackID)
        let old = records[key]
        records[key, default: TempoRecord()].chosen = bpm
        if save() { return true }
        records[key] = old
        return false
    }

    /// Takes the next possible tempo instead of a wrong one. `nil` when no other is known or it cannot be saved.
    func correct(_ trackID: Track.ID) -> Double? {
        let record = records[Self.key(trackID)] ?? TempoRecord()
        guard let next = TempoRules.next(after: record.tempo?.bpm, sections: record.sections, named: record.named),
              choose(next, for: trackID) else { return nil }
        return next
    }

    /// Also works when the file could not be read, because the user asked to delete it.
    func removeAll() {
        records = [:]
        canWrite = true
        save()
    }

    func needsMeasuring(_ source: TempoSource) -> Bool {
        let record = records[Self.key(source.track.id)]
        if record?.chosen != nil { return false }
        // Files in chosen folders can be on a server, so their dates are not checked for every list.
        guard let file = source.file else { return record?.sections.isEmpty ?? true }
        guard let date = TempoAnalyzer.fileDate(file) else { return false }
        return record?.sections.isEmpty ?? true || record?.fileDate != date
    }

    /// Measures files and keeps every finished one, also when the rest is cancelled.
    func measure(
        _ sources: [TempoSource], progress: (Int) -> Void = { _ in },
        open: @escaping @MainActor (Track) async throws -> LocalFile
    ) async {
        var waiting = sources.makeIterator()
        var done = 0
        await withTaskGroup(of: (Track.ID, TempoMeasurement?).self) { group in
            for _ in 0..<Self.atOnce {
                guard let source = waiting.next() else { break }
                group.addTask(priority: .utility) { (source.track.id, await Self.measure(source.track, open: open)) }
            }
            for await (trackID, measurement) in group {
                if Task.isCancelled {
                    group.cancelAll()
                    break
                }
                if let measurement { remember(measurement, for: trackID) }
                done += 1
                progress(done)
                if done.isMultiple(of: 25) { save() }
                if let next = waiting.next() {
                    group.addTask(priority: .utility) { (next.track.id, await Self.measure(next.track, open: open)) }
                }
            }
        }
        save()
    }

    /// `nil` when the file cannot be reached now, so it is tried again another time.
    private static func measure(_ track: Track, open: @MainActor (Track) async throws -> LocalFile) async -> TempoMeasurement? {
        guard let file = try? await open(track) else { return nil }
        do {
            return try await TempoAnalyzer.measure(file)
        } catch {
            // A damaged file is remembered as unclear, so it is not decoded again and again.
            return TempoMeasurement(fileDate: TempoAnalyzer.fileDate(file.url))
        }
    }

    private func remember(_ measurement: TempoMeasurement, for trackID: Track.ID) {
        var record = records[Self.key(trackID)] ?? TempoRecord()
        record.sections = measurement.sections
        record.named = measurement.named
        record.fileDate = measurement.fileDate
        records[Self.key(trackID)] = record
    }

    @discardableResult
    private func save() -> Bool {
        guard canWrite else { return false }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(records).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            return false
        }
    }

    private static func key(_ trackID: Track.ID) -> String {
        Data(SHA256.hash(data: Data(trackID.utf8))).base64EncodedString()
    }
}
