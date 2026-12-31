import SwiftUI

/// Shows why the smart lists could not be read or saved.
struct SmartListMessage: ViewModifier {
    @Bindable var store: SmartListStore

    func body(content: Content) -> some View {
        content.alert("Pametni seznami", item: $store.message) { _ in
            Button("V redu", role: .cancel) {}
        } message: { Text($0) }
    }
}
