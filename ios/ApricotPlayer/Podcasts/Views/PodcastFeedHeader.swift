import SwiftUI

struct PodcastFeedHeader: View {
    let title: String
    let author: String
    let summary: String
    var category = ""

    var body: some View {
        Section {
            VStack(alignment: .leading) {
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if !author.isEmpty { Text(author).font(.subheadline).foregroundStyle(.secondary) }
                if !category.isEmpty { Text("Kategorija: \(category)").font(.subheadline) }
            }
            if !summary.isEmpty {
                DisclosureGroup("Opis podkasta") { Text(PodcastHTML.linked(summary)) }
            }
        }
    }
}
