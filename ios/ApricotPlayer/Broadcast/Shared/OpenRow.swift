import SwiftUI

/// A row that opens a screen. A button, so the list knows where to return.
struct OpenRow: View {
    let title: String
    let symbol: String
    var detail = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Label {
                    VStack(alignment: .leading) {
                        Text(title)
                        if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                    }
                } icon: {
                    Image(systemName: symbol).accessibilityHidden(true)
                }
                Spacer()
                Image(systemName: "chevron.forward").foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .tint(.primary)
    }
}
