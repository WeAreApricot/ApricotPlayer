import SwiftUI

struct ShareView: View {
    private enum Focus { case title, problem }

    @State var model: ShareModel
    @AccessibilityFocusState private var focus: Focus?

    var body: some View {
        NavigationStack {
            Form {
                switch model.phase {
                case .reading:
                    ProgressView("Berem deljeno vsebino")
                case .refused(let reason):
                    Section { Text(reason).accessibilityFocused($focus, equals: .problem) }
                case .ready, .saving:
                    content
                }
            }
            .navigationTitle("ApricotPlayer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isRefused ? "Zapri" : "Prekliči", action: model.cancel)
                        .disabled(model.isCommitted)
                }
            }
        }
        .task { await model.read() }
        .onChange(of: model.phase) { _, phase in
            if case .refused = phase { focus = .problem }
            if phase == .ready { focus = model.failure == nil ? .title : .problem }
        }
    }

    @ViewBuilder private var content: some View {
        if let failure = model.failure {
            Section { Text(failure).accessibilityFocused($focus, equals: .problem) }
        }
        Section {
            ForEach(model.titles.indices, id: \.self) { index in
                if index == 0 {
                    Text(model.titles[index]).font(.headline).accessibilityFocused($focus, equals: .title)
                } else {
                    Text(model.titles[index])
                }
            }
        } footer: {
            if model.skipped > 0 { Text("Izpuščene nepodprte ali zasebne povezave: \(model.skipped)") }
        }
        if model.phase == .saving {
            Section { ProgressView("Shranjujem") }
        } else {
            Section {
                Button("Poslušaj pozneje", systemImage: "clock") { model.save(.later) }
                Button("Dodaj v knjižnico", systemImage: "books.vertical") { model.save(.library) }
                Button("Predvajaj ob naslednjem odprtju", systemImage: "play") { model.save(.play) }
            } footer: {
                Text("Vsebino najdeš v ApricotPlayerju, ko ga naslednjič odpreš. Povezava mora voditi neposredno do zvoka ali videa.")
            }
        }
    }

    private var isRefused: Bool {
        if case .refused = model.phase { true } else { false }
    }
}
