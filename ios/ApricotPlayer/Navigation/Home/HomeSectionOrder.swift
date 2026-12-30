import SwiftUI

struct HomeSectionOrder: View {
    @AppStorage(HomeSection.orderKey) private var order = ""
    @AccessibilityFocusState private var focus: HomeSection?

    var body: some View {
        let sections = HomeSection.ordered(order)
        Section("Poslušaj") {
            ForEach(sections, id: \.self) { section in
                Text(section.title)
                    .frame(minHeight: 44)
                    .accessibilityActions {
                        if section != sections.first { Button("Premakni višje") { move(section, by: -1) } }
                        if section != sections.last { Button("Premakni nižje") { move(section, by: 1) } }
                    }
                    .accessibilityFocused($focus, equals: section)
            }
            .onMove { offsets, target in
                var list = sections
                list.move(fromOffsets: offsets, toOffset: target)
                save(list)
            }
        }
    }

    private func move(_ section: HomeSection, by offset: Int) {
        var list = HomeSection.ordered(order)
        guard let index = list.firstIndex(of: section), list.indices.contains(index + offset) else { return }
        list.swapAt(index, index + offset)
        save(list)
        focus = section
        Announcer.post(String(localized: "Mesto \(index + offset + 1) od \(list.count)"))
    }

    private func save(_ list: [HomeSection]) { order = list.map(\.rawValue).joined(separator: ",") }
}
