import SwiftUI

struct RecordingDraftRow: View {
    let draft: URL
    @Environment(Library.self) private var library
    @State private var recorder = RecorderModel.shared
    @State private var isConfirming = false

    var body: some View {
        VStack(alignment: .leading) {
            Text("Snemanje \(RecorderModel.date(of: draft), format: .dateTime.day().month().hour().minute())")
            ViewThatFits(in: .horizontal) {
                HStack { buttons }
                VStack(alignment: .leading) { buttons }
            }
            .buttonStyle(.bordered)
        }
        .confirmationDialog("Trajno izbrišem nedokončano snemanje?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Izbriši snemanje", role: .destructive) { recorder.discard(draft) }
        }
    }

    @ContentBuilder private var buttons: some View {
        Button("Obnovi", systemImage: "arrow.uturn.backward", action: recover)
            .disabled(recorder.state != .idle)
        Button("Izbriši", systemImage: "trash", role: .destructive) { isConfirming = true }
    }

    private func recover() {
        Task { await recorder.recover(draft, library: library) }
    }
}
