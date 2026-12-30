import SwiftUI

struct ProgrammeRow: View {
    let programme: Programme

    var body: some View {
        VStack(alignment: .leading) {
            Text(programme.title).font(.headline)
            Text(programme.hours).font(.subheadline).foregroundStyle(.secondary)
            if !programme.details.isEmpty { Text(programme.details) }
        }
        .accessibilityElement(children: .combine)
    }
}
