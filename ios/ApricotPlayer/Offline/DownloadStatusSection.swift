import SwiftUI

struct DownloadStatusSection: View {
    @Environment(Downloads.self) private var downloads
    let title: LocalizedStringKey
    let records: [DownloadRecord]
    let focus: AccessibilityFocusState<DownloadFocus?>.Binding
    let authorize: (DownloadRecord) -> Void
    let remove: (DownloadRecord) -> Void

    var body: some View {
        if records.isEmpty == false {
            Section(title) {
                ForEach(records) { record in
                    DownloadStatusRow(
                        record: record, progress: downloads.progress[record.id],
                        cancel: { cancel(record) }, retry: { retry(record) },
                        allowCellular: { allowCellular(record) },
                        authorize: { authorize(record) }, remove: { remove(record) }
                    )
                    .accessibilityFocused(focus, equals: .row(record.id))
                }
            }
        }
    }

    /// The row moves to another section, so focus follows it there.
    private func cancel(_ record: DownloadRecord) {
        Task {
            await downloads.cancel(record.id)
            focus.wrappedValue = .row(record.id)
        }
    }

    private func allowCellular(_ record: DownloadRecord) {
        Task { await downloads.allowCellular(record.id) }
    }

    private func retry(_ record: DownloadRecord) {
        downloads.retry(record.id)
        focus.wrappedValue = .row(record.id)
    }
}
