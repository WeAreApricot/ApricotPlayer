import SwiftUI

struct SyncChangeSection: View {
    let title: LocalizedStringResource
    let changes: [SyncChange]

    var body: some View {
        if !changes.isEmpty {
            Section {
                SyncChangeGroup(title: "Dodano", changes: changes.filter { $0.old == nil })
                SyncChangeGroup(title: "Spremenjeno", changes: changes.filter { $0.old != nil && $0.new != nil })
                SyncChangeGroup(title: "Izbrisano", changes: changes.filter { $0.new == nil })
            } header: {
                Text(title)
            }
        }
    }
}
