import SwiftUI

struct RadioSurpriseView: View {
    private struct Row: Identifiable {
        let directory: RadioDirectory
        let title: String
        let symbol: String
        var id: String { directory.rawValue }
    }

    private let rows = [
        Row(directory: .countries, title: String(localized: "Naključno iz države"), symbol: "globe"),
        Row(directory: .regions, title: String(localized: "Naključno iz regije"), symbol: "map"),
        Row(directory: .tags, title: String(localized: "Naključno iz žanra ali oznake"), symbol: "tag"),
    ]

    var body: some View {
        ReturningList(rowIDs: rows.map(\.id)) { navigator in
            SurpriseButton(title: String(localized: "Naključno iz vseh postaj"), category: .all)
            ForEach(rows) { row in
                OpenRow(title: row.title, symbol: row.symbol) {
                    navigator.open(.directory(row.directory, isSurprise: true), from: row.id)
                }
                .accessibilityFocused(navigator.focus, equals: row.id)
            }
        } screen: { (destination: RadioDestination) in
            RadioDestinationView(destination: destination)
        }
        .navigationTitle("Presenti me")
    }
}
