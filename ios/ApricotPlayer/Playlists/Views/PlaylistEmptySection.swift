import SwiftUI

struct PlaylistEmptySection: View {
    let isDeleted: Bool
    let focus: AccessibilityFocusState<PlaylistFocus?>.Binding
    let add: () -> Void

    var body: some View {
        Section {
            if isDeleted {
                Text("Tega seznama ni več.")
                    .accessibilityFocused(focus, equals: .empty)
            } else {
                Text("Seznam je prazen.")
                    .accessibilityFocused(focus, equals: .empty)
                Button("Dodaj iz knjižnice", systemImage: "books.vertical", action: add)
            }
        }
    }
}
