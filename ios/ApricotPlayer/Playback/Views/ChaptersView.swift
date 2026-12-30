import SwiftUI

struct ChaptersView: View {
    @Environment(Player.self) private var player

    var body: some View {
        ScrollViewReader { proxy in
            List(player.chapters) { chapter in
                ChapterRow(chapter: chapter, isCurrent: chapter.id == player.currentChapterID)
            }
            .onAppear {
                proxy.scrollTo(player.currentChapterID, anchor: .center)
            }
        }
        .overlay {
            if player.chapters.isEmpty {
                ContentUnavailableView("Ta vsebina nima poglavij", systemImage: "book")
            }
        }
        .navigationTitle("Poglavja")
    }
}
