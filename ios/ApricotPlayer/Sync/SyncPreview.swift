import Foundation

/// Everything read for one sync, waiting for the user's decision.
struct SyncPreview: Identifiable, Sendable {
    let plan: SyncPlan
    let blocked: Set<String>
    let episodes: EpisodeMemory
    let desktop: DesktopData
    let contents: SyncFolder.Contents
    /// nil for a one-time import of files.
    let folder: URL?

    var id: UUID { plan.id }
    var skipped: Int { plan.phone.skipped + plan.computer.skipped }

    init(phone: PhoneData, desktop: DesktopData, contents: SyncFolder.Contents, folder: URL?, base: SyncRecords?) {
        let blocked = phone.privateAddresses.union(desktop.privateAddresses)
        self.blocked = blocked
        episodes = phone.memory
        self.desktop = desktop
        self.contents = contents
        self.folder = folder
        plan = SyncPlan(
            phone: phone.snapshot(hiding: blocked), computer: desktop.snapshot(hiding: blocked),
            base: base, writesComputer: folder != nil
        )
    }
}
