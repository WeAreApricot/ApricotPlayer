import SwiftUI

struct DriveCategoriesView: View {
    @Environment(DriveSyncModel.self) private var model
    @Environment(Library.self) private var library

    var body: some View {
        List {
            Section {
                ForEach(SyncCategory.allCases, id: \.self) { category in
                    Toggle(category.title, isOn: binding(category))
                        .disabled(category == .history && !library.keepsHistory)
                }
            } footer: {
                Text("Izklopljena vrsta ostane nespremenjena na iPhonu in v Google Drive. Zvočne datoteke, zasebni naslovi, podkasti, radijske postaje, YouTube in Spotify se z iPhonom ne sinhronizirajo, na računalnikih pa ostanejo.")
            }
        }
        .navigationTitle("Kaj se sinhronizira")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func binding(_ category: SyncCategory) -> Binding<Bool> {
        Binding {
            model.status?.state.categories.contains(category) == true && (category != .history || library.keepsHistory)
        } set: { isOn in
            Task { await model.setCategory(category, isOn: isOn) }
        }
    }
}
