import SwiftUI

struct DriveConflictRow: View {
    let conflict: DriveConflict

    var body: some View {
        VStack(alignment: .leading) {
            Text(conflict.title).font(.headline)
            Text(conflict.category.title).font(.subheadline)
            Group {
                Text("iPhone: \(conflict.summary(of: conflict.local)), spremenjeno \(conflict.local.date, format: .dateTime.day().month().hour().minute())")
                Text("Druga naprava: \(conflict.summary(of: conflict.remote)), spremenjeno \(conflict.remote.date, format: .dateTime.day().month().hour().minute())")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
