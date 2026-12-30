import SwiftUI

struct ExportOptionsSection: View {
    @Binding var format: AudioExportFormat
    @Binding var quality: AudioExportQuality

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
        } header: {
            Text("Oblika rezultata")
        } footer: {
            Text("Nastane nova datoteka, izvirnik ostane nespremenjen. Podatki o izvajalcu in albumu se ohranijo v formatu M4A. Med izvozom naj bo aplikacija odprta.")
        }
    }
}
