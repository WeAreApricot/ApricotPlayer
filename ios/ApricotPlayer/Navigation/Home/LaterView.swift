import SwiftUI

struct LaterView: View {
    @AppStorage(Library.removesFinishedKey) private var removesFinished = false

    var body: some View {
        TrackCollection(source: .later)
            .toolbar {
                ToolbarItem {
                    Menu("Možnosti seznama", systemImage: "ellipsis") {
                        Toggle("Odstrani po poslušanju", systemImage: "checkmark.circle", isOn: $removesFinished)
                    }
                }
            }
    }
}
