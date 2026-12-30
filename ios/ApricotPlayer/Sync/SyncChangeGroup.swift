import SwiftUI

struct SyncChangeGroup: View {
    let title: LocalizedStringResource
    let changes: [SyncChange]

    var body: some View {
        if !changes.isEmpty {
            DisclosureGroup {
                ForEach(changes) { change in
                    VStack(alignment: .leading) {
                        Text(change.title)
                        Text(change.category.title)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } label: {
                LabeledContent {
                    Text(changes.count, format: .number)
                } label: {
                    Text(title)
                }
            }
        }
    }
}
