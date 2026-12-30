import Foundation
import Observation

@MainActor @Observable
final class BackupModel {
    /// The work that runs now.
    enum Work { case exporting, reading, restoring, undoing }

    private(set) var work: Work?
    private(set) var canUndo = false
    var document: BackupDocument?
    var preview: RestorePreview?
    var notice: SyncNotice?

    @ObservationIgnored private var omitted = 0
    /// Shown after the preview has closed, because one screen cannot show both.
    @ObservationIgnored private var resultAfterPreview: SyncNotice?
    @ObservationIgnored private let restorePoint: RestorePoint

    init(restorePoint: RestorePoint = RestorePoint()) { self.restorePoint = restorePoint }

    func refresh() { canUndo = restorePoint.isAvailable }

    // MARK: Export

    func prepare(_ stores: PhoneStores) async {
        guard begin(.exporting) else { return }
        defer { work = nil }
        stores.player?.savePosition()
        do {
            let contents: PhoneContents
            do { contents = try await stores.read() } catch { throw BackupError.unreadableData }
            let (backup, data) = try await PhoneBackup.encode(contents)
            omitted = backup.omitted
            document = BackupDocument(data: data, name: backup.fileName)
        } catch {
            fail(String(localized: "Kopija ni narejena"), error)
        }
    }

    func exported(_ result: Result<URL, any Error>) {
        document = nil
        switch result {
        case .success:
            guard omitted > 0 else { return Announcer.post(String(localized: "Varnostna kopija je shranjena"), short: String(localized: "Shranjeno"), isUrgent: true) }
            notice = SyncNotice(
                title: String(localized: "Varnostna kopija je shranjena"),
                message: String(localized: "V njej ni zasebnih vnosov, ker kopija ne sme vsebovati prijav in zasebnih naslovov. Število izpuščenih: \(omitted).")
            )
        case .failure(let error):
            fail(String(localized: "Kopija ni shranjena"), error)
        }
    }

    // MARK: Restore

    func open(_ result: Result<URL, any Error>, stores: PhoneStores) async {
        guard begin(.reading) else { return }
        defer { work = nil }
        do {
            let backup = try await PhoneBackup.read(result.get())
            let current: PhoneContents
            do { current = try await stores.read() } catch { throw BackupError.unreadableData }
            preview = RestorePreview(backup: backup, saved: BackupSummary(backup.contents), current: BackupSummary(current))
        } catch {
            fail(String(localized: "Kopije ni mogoče odpreti"), error)
        }
    }

    func restore(_ preview: RestorePreview, to stores: PhoneStores, drive: DriveSyncModel) async {
        guard begin(.restoring) else { return }
        do {
            let stopsSync = try await drive.pauseForRestore()
            try await restorePoint.restore(preview.backup, to: stores)
            resultAfterPreview = SyncNotice(
                title: String(localized: "Podatki so obnovljeni"),
                message: stopsSync
                    ? String(localized: "Prejšnje stanje lahko vrneš z ukazom Razveljavi zadnjo obnovitev. Samodejna sinhronizacija z Google Drive je izklopljena, da se starejše stanje ne prenese na druge naprave brez tvoje odločitve.")
                    : String(localized: "Prejšnje stanje lahko vrneš z ukazom Razveljavi zadnjo obnovitev.")
            )
        } catch {
            ErrorLog.shared.record(.backup, error)
            resultAfterPreview = SyncNotice(title: String(localized: "Obnovitev ni uspela"), message: error.localizedDescription)
        }
        work = nil
        refresh()
        self.preview = nil
    }

    func previewClosed() {
        notice = resultAfterPreview
        resultAfterPreview = nil
    }

    func undo(in stores: PhoneStores, drive: DriveSyncModel) async {
        guard begin(.undoing) else { return }
        defer { work = nil }
        do {
            _ = try await drive.pauseForRestore()
            try await restorePoint.undo(in: stores)
            refresh()
            notice = SyncNotice(title: String(localized: "Prejšnje stanje je vrnjeno"), message: String(localized: "Isti ukaz te vrne na obnovljeno kopijo."))
        } catch {
            fail(String(localized: "Obnovitve ni bilo mogoče razveljaviti"), error)
        }
    }

    // MARK: Private

    private func begin(_ next: Work) -> Bool {
        guard work == nil else { return false }
        work = next
        return true
    }

    private func fail(_ title: String, _ error: any Error) {
        if (error as? CocoaError)?.code == .userCancelled { return }
        ErrorLog.shared.record(.backup, error)
        notice = SyncNotice(title: title, message: error.localizedDescription)
    }
}
