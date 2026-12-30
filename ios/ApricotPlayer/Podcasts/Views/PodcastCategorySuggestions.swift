import SwiftUI

struct PodcastCategorySuggestions: View {
    let categories: [String]
    @Binding var selection: String

    var body: some View {
        if !categories.isEmpty {
            Menu("Izberi obstoječo kategorijo") {
                ForEach(categories, id: \.self) { category in
                    Button(category) { selection = category }
                }
            }
        }
    }
}
