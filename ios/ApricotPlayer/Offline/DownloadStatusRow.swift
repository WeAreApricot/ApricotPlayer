import SwiftUI

/// A transfer that is running or needs attention.
struct DownloadStatusRow: View {
    let record: DownloadRecord
    let progress: DownloadProgress?
    let cancel: () -> Void
    let retry: () -> Void
    let allowCellular: () -> Void
    let authorize: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading) {
            VStack(alignment: .leading) {
                Text(record.track.title)
                    .font(.headline)
                if record.track.subtitle.isEmpty == false {
                    Text(record.track.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Text(record.status(progress: progress))
                    .font(.subheadline)
                if record.state == .downloading {
                    ProgressView(value: progress?.fraction ?? 0)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityActions {
                DownloadRowActions(
                    record: record, cancel: cancel, retry: retry, allowCellular: allowCellular,
                        authorize: authorize, remove: remove
                )
            }

            ViewThatFits(in: .horizontal) {
                HStack {
                    DownloadRowActions(
                        record: record, cancel: cancel, retry: retry, allowCellular: allowCellular,
                        authorize: authorize, remove: remove
                    )
                }
                VStack(alignment: .leading) {
                    DownloadRowActions(
                        record: record, cancel: cancel, retry: retry, allowCellular: allowCellular,
                        authorize: authorize, remove: remove
                    )
                }
            }
            // Several buttons in one list row need their own hit areas.
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }
}
