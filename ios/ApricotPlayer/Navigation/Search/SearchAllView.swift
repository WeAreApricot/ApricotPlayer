import SwiftUI

/// All results of one section.
struct SearchAllView: View {
    let section: SearchSection
    let results: SearchResults

    var body: some View {
        let hits = results.hits(in: section)
        ReturningList(rowIDs: hits.map { $0.rowID(in: section) }) { (navigator: ListNavigator<SearchRoute>) in
            ForEach(hits) { hit in SearchRow(hit: hit, rowID: hit.rowID(in: section), navigator: navigator) }
        } screen: { route in
            SearchRouteView(route: route, results: results)
        }
        .navigationTitle(Text(section.title))
        .navigationBarTitleDisplayMode(.inline)
        .recordsStations(results.stations(in: [section]))
    }
}
