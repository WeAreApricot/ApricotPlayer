import SwiftUI

struct ExportOptionsSection: View {
    @Binding var format: AudioExportFormat
    @Binding var quality: AudioExportQuality
    /// Offered by the converter only.
    var rate: Binding<AudioExportRate>?
    var isMono: Binding<Bool>?

    var body: some View {
        Section {
            Picker("Format", selection: $format) {
                ForEach(AudioExportFormat.allCases) { Text($0.title).tag($0) }
            }
            if format == .aac {
                Picker("Kakovost", selection: $quality) {
                    ForEach(AudioExportQuality.allCases) { Text($0.title).tag($0) }
                }
            }
            if let rate {
                Picker("Frekvenca vzorčenja", selection: rate) {
                    ForEach(AudioExportRate.allCases) { Text($0.title).tag($0) }
                }
            }
            if let isMono { Toggle("Združi v en kanal", isOn: isMono) }
        } header: {
            Text("Oblika rezultata")
        } footer: {
            Text("Nastane nova datoteka, izvirnik ostane nespremenjen. V formatih M4A in FLAC se ohranijo naslov, izvajalec, album in naslovnica, v WAV in AIFF pa ne.")
        }
    }
}
