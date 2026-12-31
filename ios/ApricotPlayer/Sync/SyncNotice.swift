import Foundation

struct SyncNotice: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}
