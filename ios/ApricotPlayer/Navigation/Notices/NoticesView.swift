import SwiftUI

struct NoticesView: View {
    @Environment(Player.self) private var player
    @Environment(Downloads.self) private var downloads
    @State private var isConfirmingRemoval = false
    @State private var showsSettings = false
    private let center = NoticeCenter.shared
    private let podcasts = PodcastStore.shared

    var body: some View {
        ReturningList(rowIDs: center.notices.map(\.id)) { (navigator: ListNavigator<NoticeTarget>) in
            if let message = center.message { Label(message, systemImage: "exclamationmark.triangle") }
            ForEach(center.notices) { notice in
                NoticeRow(notice: notice) {
                    navigator.open(notice.target, from: notice.id)
                    center.setRead(true, id: notice.id)
                }
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    if let track = track(of: notice) {
                        Button("Predvajaj", systemImage: "play") {
                            center.setRead(true, id: notice.id)
                            player.play(track)
                        }
                        .tint(.green)
                    }
                    if let record = failed(notice) {
                        Button("Ponovi prenos", systemImage: "arrow.clockwise") { downloads.retry(record.id) }.tint(.indigo)
                    }
                }
                .swipeActions(allowsFullSwipe: false) {
                    Button("Izbriši obvestilo", systemImage: "trash", role: .destructive) {
                        navigator.willRemove(notice.id)
                        center.remove(notice.id)
                    }
                    Button(notice.isRead ? "Označi kot neprebrano" : "Označi kot prebrano",
                           systemImage: notice.isRead ? "envelope.badge" : "envelope.open") {
                        center.setRead(!notice.isRead, id: notice.id)
                    }
                    .tint(.blue)
                }
                .accessibilityFocused(navigator.focus, equals: notice.id)
                .id(notice.id)
            }
        } screen: { target in
            NoticeTargetView(target: target)
        }
        .overlay {
            if center.notices.isEmpty {
                ContentUnavailableView("Ni obvestil", systemImage: "bell",
                                       description: Text("Tukaj se zberejo nove epizode ter končani in neuspeli prenosi."))
            }
        }
        .navigationTitle("Obvestila")
        .toolbar {
            ToolbarItem {
                Menu("Možnosti obvestil", systemImage: "ellipsis") {
                    if center.unreadCount > 0 {
                        Button("Označi vse kot prebrano", systemImage: "envelope.open", action: markAllRead)
                    }
                    Button("Sistemska obvestila", systemImage: "bell") { showsSettings = true }
                    if !center.notices.isEmpty {
                        Button("Izbriši vsa obvestila", systemImage: "trash", role: .destructive) { isConfirmingRemoval = true }
                    }
                }
            }
        }
        .sheet(isPresented: $showsSettings) { NoticeSettingsView() }
        .alert("Izbrišem vsa obvestila?", isPresented: $isConfirmingRemoval) {
            Button("Izbriši vsa", role: .destructive, action: center.removeAll)
            Button("Prekliči", role: .cancel) { }
        } message: {
            Text("Epizode in prenosi ostanejo.")
        }
        .task { await podcasts.load() }
    }

    private func markAllRead() {
        center.markAllRead()
        PodcastSpeech.announce(String(localized: "Vsa obvestila so prebrana"))
    }

    /// The download behind a notice; other recordings than episodes are named by their download.
    private func record(of notice: AppNotice) -> DownloadRecord? {
        downloads.records.first { $0.track.id == notice.trackID || $0.id.uuidString == notice.trackID }
    }

    private func track(of notice: AppNotice) -> Track? {
        podcasts.context(of: notice.trackID)?.track ?? record(of: notice)?.track
    }

    private func failed(_ notice: AppNotice) -> DownloadRecord? {
        guard notice.kind == .downloadFailed, let record = record(of: notice), record.canRetry else { return nil }
        return record
    }
}
