import SwiftUI

/// The system shows notifications only for what is turned on here.
struct NoticeSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(DownloadNotices.settingKey) private var notifiesDownloads = false
    @State private var errorMessage: String?
    private let podcasts = PodcastStore.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Nove epizode", isOn: episodes)
                    Toggle("Končani in neuspeli prenosi", isOn: transfers)
                } footer: {
                    Text("Seznam Obvestila v aplikaciji deluje tudi brez sistemskih obvestil. Obveščanje posameznega podkasta izklopiš v njegovih nastavitvah.")
                }
            }
            .navigationTitle("Sistemska obvestila")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Končano", systemImage: "checkmark") { dismiss() } }
            }
            .task { await podcasts.load() }
            .errorAlert($errorMessage)
        }
    }

    // The switch turns on only after iOS allows it, so it never claims more than is true.
    private var episodes: Binding<Bool> {
        Binding { podcasts.library.notificationsEnabled } set: { isOn in
            Task {
                do { try await podcasts.setNotificationsEnabled(isOn) } catch { errorMessage = error.localizedDescription }
            }
        }
    }

    private var transfers: Binding<Bool> {
        Binding { notifiesDownloads } set: { isOn in
            Task {
                if isOn, !(await PodcastNotifier().requestPermission()) {
                    errorMessage = PodcastError.notificationsDenied.localizedDescription
                } else {
                    notifiesDownloads = isOn
                }
            }
        }
    }
}
