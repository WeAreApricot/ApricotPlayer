import Foundation
import Observation

@MainActor
@Observable
final class SyncModel {
    private(set) var state = SyncState()
    private(set) var hasBackup = false
    private(set) var isWorking = false
    var preview: SyncPreview?
    /// Files that still need a password or a recovery key.
    var locked: SyncImport?
    private(set) var unlockError: String?
    var decision = SyncDecision()
    var notice: SyncNotice?

    /// Shown once the open sheet has closed, so only one of them is on screen.
    private var pendingNotice: SyncNotice?
    private var pendingPreview: SyncPreview?
    private let engine: SyncEngine

    init(store: SyncStore = SyncStore()) {
        engine = SyncEngine(store: store)
    }

    func load() async {
        await work { try await refresh() }
    }

    func choose(_ result: Result<URL, any Error>, library: Library) async {
        await work {
            state = try await engine.remember(folder: result.get())
            show(try await engine.preview(phone: read(library)))
        }
    }

    func review(library: Library) async {
        await work { show(try await engine.preview(phone: read(library))) }
    }

    func importFiles(_ result: Result<[URL], any Error>, library: Library) async {
        await work {
            let files = try await engine.read(result.get())
            if files.lockedNames.isEmpty {
                show(try await engine.preview(phone: read(library), importing: files))
            } else {
                unlockError = nil
                locked = files
            }
        }
    }

    /// A wrong secret leaves the question open. Other errors close it.
    func unlock(_ files: SyncImport, secret: String, library: Library) async {
        await work {
            unlockError = nil
            do {
                let files = try await engine.unlock(files, secret: secret)
                if files.lockedNames.isEmpty {
                    pendingPreview = try await engine.preview(phone: read(library), importing: files)
                    locked = nil
                } else {
                    locked = files
                }
            } catch SyncError.wrongSecret {
                unlockError = SyncError.wrongSecret.localizedDescription
            }
        }
        if notice != nil {
            pendingNotice = notice
            notice = nil
            locked = nil
        }
    }

    func unlockClosed() {
        if let pendingPreview { show(pendingPreview) }
        pendingPreview = nil
        previewClosed()
    }

    func apply(to library: Library) async {
        guard let preview else { return }
        let decision = decision
        await work {
            try library.saveNow()
            let written = try await engine.write(
                preview, decision: decision, phone: read(library), played: library.listening.last
            )

            // Playback may have saved something meanwhile. That stays.
            var phone = PhoneData(library: library)
            phone.memory = preview.episodes
            let drift = preview.plan.drift(in: phone.snapshot(hiding: preview.blocked))
            let mine = written.changes.filter { $0.target == .phone }
            let late = drift.intersection(mine.map(\.record))
            let changes = mine.filter { !late.contains($0.record) }
            phone.apply(changes, source: preview.plan.computer.tracks, hiding: preview.blocked)
            phone.recall(preview.episodes)
            hasBackup = true
            try phone.write(to: library)

            state = try await engine.finish(preview, decision: decision, written: written, late: late, episodes: phone.memory)
            let sent = written.changes.count - mine.count
            pendingNotice = SyncNotice(
                title: preview.folder == nil
                    ? String(localized: "Uvoz je končan") : String(localized: "Sinhronizacija je končana"),
                message: preview.folder == nil
                    ? String(localized: "Spremembe na iPhonu: \(changes.count).")
                    : String(localized: "Spremembe na iPhonu: \(changes.count). Spremembe na računalniku: \(sent).")
            )
        }
        if notice != nil {
            pendingNotice = notice
            notice = nil
        }
        self.preview = nil
    }

    func undo(library: Library) async {
        await work {
            try library.saveNow()
            let result = try await engine.undo(phone: PhoneData(library: library))
            try result.phone.write(to: library)
            try await refresh()
            notice = SyncNotice(
                title: String(localized: "Zadnja sinhronizacija je razveljavljena"),
                message: result.restoredFiles
                    ? String(localized: "Prejšnje stanje je obnovljeno.")
                    : String(localized: "Obnovljen je samo iPhone. Datoteke na računalniku so se vmes spremenile ali niso dosegljive, zato so ostale takšne, kot so.")
            )
        }
    }

    func chooseForAll(_ choice: SyncConflict.Choice) {
        for conflict in preview?.plan.conflicts ?? [] { decision[choiceFor: conflict.id] = choice }
    }

    func previewClosed() {
        notice = pendingNotice
        pendingNotice = nil
    }

    private func read(_ library: Library) async throws -> PhoneData {
        try await PhoneData.requirePodcasts()
        return PhoneData(library: library)
    }

    private func show(_ preview: SyncPreview) {
        decision = SyncDecision()
        self.preview = preview
    }

    private func refresh() async throws {
        (state, hasBackup) = try await engine.state()
    }

    private func work(_ task: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            await PodcastStore.shared.load()
            try await task()
        } catch let error as CocoaError where error.code == .userCancelled {
            return
        } catch is CancellationError {
            return
        } catch {
            notice = SyncNotice(
                title: String(localized: "Sinhronizacija ni uspela"), message: error.localizedDescription
            )
        }
    }
}
