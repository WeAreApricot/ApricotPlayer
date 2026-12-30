import SwiftUI

struct VaultDownloadSection: View {
    let title: VaultTitle
    let model: VaultModel

    var body: some View {
        Section {
            if let job = model.jobs[title.id] {
                VaultJobStatus(phase: job.phase)
            }
            VaultDownloadAction(title: title, model: model)
        } header: {
            Text("Poslušanje")
        } footer: {
            VStack(alignment: .leading) {
                Text(title.category == .movies
                     ? "Film se najprej prenese na iPhone, nato ga lahko poslušaš tudi brez povezave."
                     : "Prenese se celoten paket serije, nato se prikažejo epizode. Prenos je lahko velik.")
                Text("Med prenosom pusti ApricotPlayer odprt.")
                Text("Prenosi na tej napravi v zadnjih 24 urah: \(model.recentDownloads) od \(VaultLimits.downloadsPerDay). AudioVault ob preseženi omejitvi začasno blokira račun.")
            }
        }
    }
}
