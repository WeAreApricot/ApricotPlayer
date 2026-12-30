import SwiftUI

/// The button says the present order, so choosing another needs no announcement.
struct SortMenu: View {
    let sorting: ListSorting
    var choices = ListOrder.allCases
    var select: ((ListOrder) -> Void)?

    var body: some View {
        Menu("Razvrsti po", systemImage: "arrow.up.arrow.down") {
            Picker("Razvrsti po", selection: Binding(get: { sorting.order }, set: choose)) {
                ForEach(choices) { Text($0.name).tag($0) }
            }
        }
        .accessibilityValue(sorting.order.name)
    }

    private func choose(_ order: ListOrder) {
        if let select { select(order) } else { sorting.select(order, finished: sorting.announceOrder) }
    }
}
