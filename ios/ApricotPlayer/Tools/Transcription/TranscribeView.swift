import SwiftUI

/// Choice of language before a transcript is made on the device.
struct TranscribeView: View {
    let track: Track
    /// A finished or imported transcript would be lost.
    let replacesTranscript: Bool
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @AppStorage("transcription.language") private var chosen = ""
    @State private var center = TranscriptionCenter.shared
    @State private var languages: [SpeechLanguage]?
    @State private var isConfirming = false

    private var language: SpeechLanguage? { languages?.first { $0.id == chosen } }

    var body: some View {
        Form {
            if let languages {
                if languages.isEmpty {
                    Text(TranscriptionError.unavailable.localizedDescription)
                } else {
                    if !SpeechLanguage.isSlovenianSupported(in: languages) {
                        Section {
                            Text("Slovenščine iOS pri prepisovanju na napravi trenutno ne podpira. Za slovenski posnetek uvozi datoteko SRT ali VTT.")
                        }
                    }
                    choice(languages)
                }
            } else {
                ProgressView("Preverjam jezike na iPhonu")
            }
        }
        .navigationTitle("Naredi prepis")
        .task {
            let found = await SpeechLanguage.all()
            if !found.contains(where: { $0.id == chosen }) {
                chosen = found.first { $0.id == Locale.current.identifier(.bcp47) }?.id ?? ""
            }
            languages = found
        }
        .confirmationDialog("Naredim nov prepis?", isPresented: $isConfirming, titleVisibility: .visible, presenting: language) { language in
            Button(language.isInstalled ? "Naredi prepis" : "Prenesi model in naredi prepis") { start(language) }
        } message: { language in
            VStack {
                if !language.isInstalled {
                    Text("Za jezik \(language.name) mora iPhone od Appla prenesti jezikovni model. Lahko je velik, zato je bolje uporabiti Wi-Fi. Posnetek ostane na iPhonu.")
                }
                if replacesTranscript { Text("Novi prepis bo zamenjal obstoječega.") }
            }
        }
    }

    @ViewBuilder private func choice(_ languages: [SpeechLanguage]) -> some View {
        Section {
            Picker("Jezik posnetka", selection: $chosen) {
                if language == nil { Text("Izberi jezik").tag("") }
                ForEach(languages) { language in
                    Text(language.isInstalled ? language.name : String(localized: "\(language.name), model še ni prenesen")).tag(language.id)
                }
            }
            .pickerStyle(.navigationLink)
        } footer: {
            Text("Govor se prepiše na iPhonu. Posnetek in prepis ne zapustita naprave.")
        }
        Section {
            Button("Naredi prepis", systemImage: "text.badge.plus", action: ask)
                .disabled(language == nil || center.isRunning)
        } footer: {
            if let other = center.track { Text("Najprej se mora končati prepis posnetka \(other.title).") }
        }
    }

    private func ask() {
        guard let language else { return }
        if language.isInstalled, !replacesTranscript { start(language) } else { isConfirming = true }
    }

    private func start(_ language: SpeechLanguage) {
        center.start(track, language: language.locale, resumes: false, library: library)
        dismiss()
    }
}
