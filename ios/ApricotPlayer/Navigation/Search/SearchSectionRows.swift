import SwiftUI

/// One section with its first results, its state and the way to all of them.
struct SearchSectionRows: View {
    static let limit = 5

    let section: SearchSection
    let hits: [SearchHit]
    let model: SearchModel
    let navigator: ListNavigator<SearchRoute>

    var body: some View {
        // Local sections without results would only be in the way. Online ones stay in their place.
        if !hits.isEmpty || section.isOnline {
            Section(String(localized: section.title)) {
                ForEach(hits.prefix(Self.limit)) { hit in
                    SearchRow(hit: hit, rowID: hit.rowID(in: section), navigator: navigator)
                }
                if hits.count > Self.limit {
                    OpenRow(title: String(localized: section.wholeTitle), symbol: "list.bullet",
                            detail: String(localized: "Število: \(hits.count)")) {
                        navigator.open(.all(section), from: section.wholeID)
                    }
                    .frame(minHeight: 44)
                    .accessibilityFocused(navigator.focus, equals: section.wholeID)
                    .id(section.wholeID)
                }
                if section.isOnline {
                    state(model.phases[section] ?? .idle)
                }
            }
        }
    }

    @ViewBuilder private func state(_ phase: LoadPhase) -> some View {
        switch phase {
        case .idle: EmptyView()
        case .loading: if hits.isEmpty { Text("Iščem").foregroundStyle(.secondary) }
        case .loaded: if hits.isEmpty { Text("Ni zadetkov").foregroundStyle(.secondary) }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
            Button("Poskusi znova", systemImage: "arrow.clockwise") { model.retry(section) }
        }
    }

    static func rowIDs(_ section: SearchSection, _ hits: [SearchHit]) -> [String] {
        hits.prefix(limit).map { $0.rowID(in: section) } + (hits.count > limit ? [section.wholeID] : [])
    }
}
