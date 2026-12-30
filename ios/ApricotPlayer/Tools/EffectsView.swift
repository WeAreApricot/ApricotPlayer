import SwiftUI

struct EffectsView: View {
    let track: Track
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    @Environment(Player.self) private var player
    @State private var center = ExportCenter.shared
    @State private var preview = EffectsPreview()
    @State private var effects = AudioEffects()
    @State private var preset = EqualizerPreset.flat
    @State private var format = AudioExportFormat.aac
    @State private var quality = AudioExportQuality.standard
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                Text(track.title)
                    .font(.headline)
            }
            Section("Hitrost in višina tona") {
                EffectSlider(
                    title: "Hitrost", value: $effects.tempo, range: AudioEffects.tempoRange, step: 0.05,
                    valueText: effects.tempo.formatted(.number.precision(.fractionLength(0...2))) + "-krat"
                )
                EffectSlider(
                    title: "Višina tona", value: $effects.semitones, range: AudioEffects.pitchRange, step: 1,
                    valueText: ToolText.semitones(effects.semitones)
                )
            }
            Section("Izenačevalnik") {
                Picker("Prednastavitev", selection: $preset) {
                    ForEach(EqualizerPreset.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Prepreči popačenje ob ojačanju", isOn: $effects.preventsClipping)
                DisclosureGroup("Posamezni frekvenčni pasovi") {
                    ForEach(AudioEffects.frequencies.enumerated(), id: \.element) { index, frequency in
                        EffectSlider(
                            title: "\(Int(frequency)) Hz", value: $effects.gains[index], range: AudioEffects.gainRange, step: 1,
                            valueText: ToolText.decibels(effects.gains[index])
                        )
                    }
                }
            }
            Section {
                Button(action: togglePreview) {
                    Label(
                        preview.isActive ? "Ustavi preizkus" : "Preizkusi 15 sekund",
                        systemImage: preview.isActive ? "stop" : "play"
                    )
                }
                .disabled(RecorderModel.shared.isActive)
                if let errorMessage = errorMessage ?? preview.errorMessage {
                    Text(errorMessage)
                }
                Button("Ponastavi učinke", systemImage: "arrow.counterclockwise", action: reset)
                    .disabled(effects == AudioEffects())
            } footer: {
                Text("Preizkus se začne pri trenutnem položaju posnetka in ustavi predvajalnik.")
            }
            ExportOptionsSection(format: $format, quality: $quality)
            Section {
                Button("Izvozi obdelan posnetek", systemImage: "square.and.arrow.down", action: export)
                    .disabled(center.isRunning || effects.isNeutral)
            } footer: {
                if effects.isNeutral {
                    Text("Najprej spremeni hitrost, višino tona ali izenačevalnik.")
                }
            }
            ExportStatusSection()
        }
        .navigationTitle("Obdelaj zvok")
        .onChange(of: preset) { effects.gains = preset.gains }
        .onChange(of: player.isPlaying) {
            if player.isPlaying { preview.stop() }
        }
        .onDisappear(perform: preview.stop)
    }

    private func reset() {
        effects = AudioEffects()
        preset = .flat
    }

    private func togglePreview() {
        if preview.isActive {
            preview.stop()
        } else if let request = makeRequest() {
            let position = player.current?.id == track.id ? player.elapsed : 0
            player.stop()
            preview.start(request, at: position)
        }
    }

    private func export() {
        guard let request = makeRequest() else { return }
        center.start(library: library) { [request] }
    }

    private func makeRequest() -> ExportRequest? {
        guard let source = LocalAudio.url(for: track, library: library, downloads: downloads) else {
            errorMessage = AudioToolError.unreadable.localizedDescription
            return nil
        }
        errorMessage = nil
        return ExportRequest(
            source: source,
            directory: ToolStorage.processed,
            title: String(localized: "\(track.title), obdelano"),
            subtitle: track.subtitle,
            effects: effects,
            format: format,
            quality: quality
        )
    }
}
