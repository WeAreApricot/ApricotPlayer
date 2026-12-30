import SwiftUI

struct EraseDataView: View {
    private enum Phase { case ready, working, finished, incomplete }

    @Environment(AppSession.self) private var session
    @Environment(DriveSyncModel.self) private var drive
    @State private var phase = Phase.ready
    @State private var isConfirming = false
    @AccessibilityFocusState private var isResultFocused: Bool

    var body: some View {
        Form {
            switch phase {
            case .finished:
                Text("Vsi podatki ApricotPlayerja na tem iPhonu so izbrisani.").accessibilityFocused($isResultFocused)
            case .incomplete:
                Text("Nekaterih podatkov ni bilo mogoče izbrisati. Znova odpri ApricotPlayer in poskusi še enkrat. Za popoln izbris lahko odstraniš tudi aplikacijo.")
                    .accessibilityFocused($isResultFocused)
            case .working:
                ProgressView("Brišem podatke")
            case .ready:
                explanation
            }
        }
        .navigationTitle("Izbris podatkov")
        .navigationBarBackButtonHidden(phase == .working)
    }

    @ViewBuilder private var explanation: some View {
        Section("Izbriše se") {
            Text("Knjižnica, zgodovina, položaji, zaznamki, seznami, podkasti, radijske postaje in nastavitve.")
            Text("Datoteke v ApricotPlayerju: uvožene kopije, prenosi, posnetki, obdelane datoteke in vsebina AudioVaulta.")
            Text("Viri IPTV, prijave, gesla in ključi, shranjeni na tem iPhonu.")
        }
        Section("Ostane") {
            Text("Izvirne datoteke v aplikaciji Datoteke in v mapah brez kopiranja, narejene varnostne kopije ter vse na računalniku in v Google Drive.")
        }
        Section {
            NavigationLink("Najprej naredi varnostno kopijo") { BackupView() }
            Button("Izbriši vse podatke", systemImage: "trash", role: .destructive) { isConfirming = true }
                .disabled(RecorderModel.shared.isActive)
                .confirmationDialog("Izbrišem vse podatke ApricotPlayerja?", isPresented: $isConfirming, titleVisibility: .visible) {
                    Button("Izbriši vse", role: .destructive, action: erase)
                } message: {
                    Text("Tega ni mogoče razveljaviti.")
                }
        } footer: {
            if RecorderModel.shared.isActive { Text("Najprej končaj snemanje.") }
        }
    }

    private func erase() {
        phase = .working
        Task {
            phase = await DataEraser(session: session, drive: drive).run() ? .finished : .incomplete
            // The focused button is gone, so VoiceOver continues with the result.
            isResultFocused = true
        }
    }
}
