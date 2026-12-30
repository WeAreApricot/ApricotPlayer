import SwiftUI

/// Shows the whole report before the user decides to share it.
struct DiagnosticsView: View {
    @Environment(AppSession.self) private var session
    @Environment(Downloads.self) private var downloads
    @State private var report: DiagnosticReport?

    var body: some View {
        List {
            if let report {
                Section {
                    ShareLink(item: report.text, subject: Text("Diagnostika ApricotPlayer")) {
                        Label("Deli poročilo", systemImage: "square.and.arrow.up")
                    }
                } footer: {
                    Text("Deli se natanko to, kar je na tem zaslonu. V poročilu ni naslovov posnetkov, spletnih naslovov, imen in gesel.")
                }
                ForEach(report.sections) { section in
                    Section(section.title) {
                        ForEach(section.rows) { row in LabeledContent(row.name, value: row.value) }
                    }
                }
            } else {
                ProgressView("Pripravljam poročilo")
            }
        }
        .navigationTitle("Diagnostika")
        .task { if report == nil { report = await DiagnosticReport(session: session, downloads: downloads) } }
    }
}
