import SwiftUI

struct DownloadSelectionRow: View {
    let record: DownloadRecord
    let isSelected: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle").foregroundStyle(.tint).accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(record.track.title)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .tint(.primary)
        .accessibilityLabel(record.track.title)
        .accessibilityValue(detail)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var detail: String {
        [record.track.subtitle, DownloadText.size(record.byteCount ?? 0)].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
