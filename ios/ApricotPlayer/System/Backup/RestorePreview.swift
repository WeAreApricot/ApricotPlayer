import Foundation

/// A chosen backup next to what is on the phone now.
struct RestorePreview: Identifiable {
    let id = UUID()
    let backup: PhoneBackup
    let saved: BackupSummary
    let current: BackupSummary
}
