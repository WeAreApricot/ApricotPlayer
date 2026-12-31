import SwiftUI

struct AnnouncementSection: View {
    var body: some View {
        Section {
            AnnouncementActions()
        } header: {
            Text("Povej")
        } footer: {
            Text("Isti ukazi so med dejanji gumba za predvajanje.")
        }
    }
}
