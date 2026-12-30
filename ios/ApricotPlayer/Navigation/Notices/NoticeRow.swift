import SwiftUI

struct NoticeRow: View {
    @Environment(\.locale) private var locale
    let notice: AppNotice
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack {
                Image(systemName: notice.symbol).frame(width: 26).foregroundStyle(.tint).accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(notice.title).font(notice.isRead ? .body : .headline)
                    Text(facts).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .tint(.primary)
        .accessibilityLabel(notice.title)
        .accessibilityValue(facts)
    }

    private var facts: String {
        let state = notice.isRead ? "" : String(localized: "Neprebrano")
        let date = notice.date.formatted(.relative(presentation: .named).locale(locale))
        return [state, String(localized: notice.kindName), notice.source, notice.detail, date]
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
