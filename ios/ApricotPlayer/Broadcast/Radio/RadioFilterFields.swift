import SwiftUI

struct RadioFilterFields: View {
    @Binding var filters: RadioFilters
    @Environment(\.locale) private var locale
    @State private var countries: [RadioDirectoryEntry] = []

    private static let codecs = ["MP3", "AAC", "AAC+", "OGG", "FLAC"]

    var body: some View {
        Section {
            Picker("Država", selection: $filters.country) {
                Text("Vse države").tag("")
                ForEach(countries) { Text($0.name).tag($0.countryCode) }
                if !filters.country.isEmpty, !countries.contains(where: { $0.countryCode == filters.country }) {
                    Text(filters.country).tag(filters.country)
                }
            }
            .pickerStyle(.navigationLink)
            LabeledContent("Regija") { field("Poljubna", $filters.region, label: "Regija") }
            LabeledContent("Jezik") { field("na primer slovenian", $filters.language, label: "Jezik, angleško ime") }
            LabeledContent("Oznake") { field("na primer rock, jazz", $filters.tags, label: "Oznake, ločene z vejicami") }
        } footer: {
            Text("Imenik uporablja angleška imena jezikov in oznak. Oznake loči z vejicami.")
        }
        Section("Kakovost") {
            Picker("Kodek", selection: $filters.codec) {
                Text("Vsi kodeki").tag("")
                ForEach(Self.codecs, id: \.self) { Text($0).tag($0) }
                if !filters.codec.isEmpty, !Self.codecs.contains(filters.codec) { Text(filters.codec).tag(filters.codec) }
            }
            BitratePicker(title: "Najnižja bitna hitrost", value: $filters.minimumBitrate)
            BitratePicker(title: "Najvišja bitna hitrost", value: $filters.maximumBitrate)
        }
        Section {
            Toggle("Samo postaje, ki so delovale ob zadnjem preverjanju", isOn: $filters.onlyWorking)
            Text("Prikazane so postaje z varno povezavo HTTPS.").font(.footnote)
        }
        .task(loadCountries)
    }

    private func field(_ prompt: LocalizedStringKey, _ text: Binding<String>, label: LocalizedStringKey) -> some View {
        TextField(prompt, text: text)
            .multilineTextAlignment(.trailing)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityLabel(label)
    }

    /// Names come from iOS, so choosing a country needs no network.
    private func loadCountries() async {
        guard countries.isEmpty else { return }
        countries = Locale.Region.isoRegions
            .filter { $0.identifier.count == 2 }
            .compactMap { region in
                locale.localizedString(forRegionCode: region.identifier).map { RadioDirectoryEntry(name: $0, countryCode: region.identifier) }
            }
            .sorted { $0.name.compare($1.name, locale: locale) == .orderedAscending }
    }
}
