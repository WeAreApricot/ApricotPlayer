import SwiftUI

struct RadioDirectoryRow: View {
    let entry: RadioDirectoryEntry
    let directory: RadioDirectory
    let isSurprise: Bool
    let open: () -> Void

    var body: some View {
        VStack {
            if isSurprise {
                SurpriseButton(title: entry.name, detail: detail, category: entry.category(in: directory))
            } else {
                OpenRow(title: entry.name, symbol: "radio", detail: detail, action: open)
            }
        }
    }

    private var detail: String {
        let count = String(localized: "Postaj: \(entry.stationCount)")
        return directory == .regions && !entry.country.isEmpty ? "\(entry.country), \(count)" : count
    }
}
