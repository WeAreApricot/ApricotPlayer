import Foundation
import Testing
@testable import ApricotPlayer

struct PlaylistEditorTests {
    private func editor(_ names: String...) -> PlaylistEditor {
        PlaylistEditor(tracks: names.map { .sample($0) })
    }

    private func names(_ editor: PlaylistEditor) -> [String] { editor.tracks.map(\.title) }

    @Test func movingARepeatedTrackMovesOnlyThatOccurrence() {
        var editor = editor("a", "b", "a")
        let first = editor.entries[0].id
        let second = editor.entries[2].id
        #expect(first != second)

        #expect(editor.move(second, .up) == 1)
        #expect(names(editor) == ["a", "a", "b"])
        #expect(editor.entries.map(\.id).prefix(2) == [first, second])
        #expect(editor.focus == .entry(second))
    }

    @Test func anEntryAtTheEdgeDoesNotMove() {
        var editor = editor("a", "b")
        #expect(editor.move(editor.entries[0].id, .up) == nil)
        #expect(editor.canUndo == false)
        #expect(PlaylistMove.available(at: 0, count: 3) == [.down, .bottom])
        #expect(PlaylistMove.available(at: 2, count: 3) == [.up, .top])
        #expect(PlaylistMove.available(at: 0, count: 1).isEmpty)
    }

    @Test func removingGoesToTheNextEntryThenToThePreviousThenToTheEmptyList() {
        var editor = editor("a", "b", "c")
        let ids = editor.entries.map(\.id)
        editor.remove([ids[1]])
        #expect(editor.focus == .entry(ids[2]))
        editor.remove([ids[2]])
        #expect(editor.focus == .entry(ids[0]))
        editor.remove([ids[0]])
        #expect(editor.focus == .empty)
    }

    @Test(arguments: [
        (PlaylistMove.up, ["b", "d", "a", "c", "e"]),
        (.down, ["a", "c", "e", "b", "d"]),
        (.top, ["b", "d", "a", "c", "e"]),
        (.bottom, ["a", "c", "e", "b", "d"]),
    ])
    func aSelectionMovesTogetherInItsOrder(move: PlaylistMove, expected: [String]) {
        var editor = editor("a", "b", "c", "d", "e")
        editor.move([editor.entries[3].id, editor.entries[1].id], move)
        #expect(names(editor) == expected)
    }

    @Test func aChangeFromElsewhereKeepsTheIdsOfWhatStays() {
        var editor = editor("a", "b", "a", "c")
        let old = editor.entries.map(\.id)
        editor.remove([old[3]])
        editor.reconcile(with: ["b", "a", "d"].map { .sample($0) })

        #expect(names(editor) == ["b", "a", "d"])
        #expect(editor.entries[0].id == old[1])
        #expect(editor.entries[1].id == old[2])
        #expect(old.contains(editor.entries[2].id) == false)
        // Undo would overwrite the change that came from elsewhere.
        #expect(editor.canUndo == false)
    }

    @Test func reconcilingWithItsOwnTracksKeepsUndo() {
        var editor = editor("a", "b")
        editor.reverse()
        editor.reconcile(with: editor.tracks)
        #expect(editor.canUndo)
        editor.undo()
        #expect(names(editor) == ["a", "b"])
        #expect(editor.canUndo == false)
    }

    @Test func draggingAndSortingKeepOccurrences() {
        var editor = editor("c", "a", "b")
        let ids = Set(editor.entries.map(\.id))
        editor.move(from: [0], to: 3)
        #expect(names(editor) == ["a", "b", "c"])
        editor.sort(by: .titleDescending)
        #expect(names(editor) == ["c", "b", "a"])
        #expect(Set(editor.entries.map(\.id)) == ids)
    }

    @Test func searchKeepsThePlaceInTheWholePlaylist() {
        let editor = editor("Pomlad", "Jesen", "pomladni dan")
        #expect(editor.rows(matching: "pomlad").map(\.index) == [0, 2])
        #expect(editor.rows(matching: "").count == 3)
    }

    @Test(arguments: [TrackOrder.shortest, .longest])
    func unknownDurationsComeLast(order: TrackOrder) {
        let tracks: [Track] = [.sample("unknown"), .sample("long", duration: 90), .sample("short", duration: 5)]
        #expect(order.sorted(tracks, track: \.self).last?.title == "unknown")
    }
}
