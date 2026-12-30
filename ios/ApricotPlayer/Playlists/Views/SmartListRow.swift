import SwiftUI

struct SmartListRow: View {
    let list: SmartList
    let focus: AccessibilityFocusState<UUID?>.Binding
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack {
                Text(list.name)
                Spacer()
                Image(systemName: "chevron.forward")
                    .font(.footnote.bold())
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityFocused(focus, equals: list.id)
    }
}
