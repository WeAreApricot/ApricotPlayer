import SwiftUI

/// The tempo of one recording: known, measured, tapped or corrected.
struct TempoView: View {
    let track: Track
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @State private var store = TempoStore.shared
    @State private var measuring: Task<Void, Never>?

    var body: some View {
        let tempo = store.tempo(for: track.id)
        let choices = store.choices(for: track.id)
        List {
            Section {
                LabeledContent("Tempo", value: tempo?.text ?? String(localized: "še ni znan"))
                if let tempo, player.current?.id == track.id, player.effectiveRate != 1 {
                    LabeledContent("Pri trenutni hitrosti", value: SongTempo(bpm: tempo.bpm * player.effectiveRate, isApproximate: tempo.isApproximate).text)
                }
            } header: {
                Text(track.title)
            }
            Section {
                if source == nil {
                    Text("Samodejno merjenje deluje pri posnetkih v napravi. Tega najprej prenesi ali tapkaj ritem.")
                } else {
                    // One button for both commands keeps the focus when it changes.
                    Button(measuring == nil ? "Izmeri samodejno" : "Prekini merjenje",
                           systemImage: measuring == nil ? "metronome" : "stop.circle", action: toggleMeasuring)
                }
            }
            TempoTapSection(track: track, save: save)
            if !choices.isEmpty {
                Section {
                    ForEach(choices) { choice in
                        TempoChoiceRow(choice: choice, isChosen: tempo.map { TempoRules.isSame($0.bpm, choice.bpm) } ?? false) {
                            save(choice.bpm)
                        }
                    }
                    if store.hasChosenTempo(track.id) {
                        Button("Pozabi izbrani tempo", systemImage: "arrow.uturn.backward") { save(nil) }
                    }
                } header: {
                    Text("Napačen tempo")
                } footer: {
                    Text("Izberi pravega. Zapomni se za ta posnetek in velja v vseh seznamih.")
                }
            }
        }
        .navigationTitle("Tempo")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear(perform: stopMeasuring)
    }

    private var source: TempoSource? { TempoSource(track, library: library) }

    private func toggleMeasuring() {
        guard measuring == nil, let source else {
            stopMeasuring()
            return
        }
        measuring = Task {
            await store.measure([source]) { [library] in try await LocalAudio.open($0, library: library) }
            guard !Task.isCancelled else { return }
            measuring = nil
            library.announce(store.tempo(for: track.id).map { String(localized: "Tempo: \($0.text)") }
                ?? String(localized: "Tempo ni jasen. Tapkaj ga v ritmu."))
        }
    }

    private func stopMeasuring() {
        measuring?.cancel()
        measuring = nil
    }

    private func save(_ bpm: Double?) {
        guard store.choose(bpm, for: track.id) else {
            library.announce(String(localized: "Tempa ni mogoče shraniti"))
            return
        }
        library.announce(store.tempo(for: track.id).map { String(localized: "Tempo za razvrščanje: \($0.text)") }
            ?? String(localized: "Izbrani tempo je pozabljen"))
    }
}
