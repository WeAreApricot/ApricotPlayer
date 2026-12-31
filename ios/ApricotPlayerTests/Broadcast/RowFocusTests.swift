import Testing
@testable import ApricotPlayer

struct RowFocusTests {
    @Test func returnsToTheSameRowAfterNewOnesArrive() {
        var focus = RowFocus()
        focus.leave(from: "b", rows: ["a", "b", "c"])
        #expect(focus.comeBack(rows: ["new", "a", "b", "c"]) == "b")
        #expect(focus.comeBack(rows: ["a", "b", "c"]) == nil)
    }

    @Test func aRemovedRowGivesWayToTheNextThenThePrevious() {
        var focus = RowFocus()
        focus.leave(from: "b", rows: ["a", "b", "c", "d"])
        #expect(focus.comeBack(rows: ["a", "d"]) == "d")
        focus.leave(from: "d", rows: ["a", "b", "d"])
        #expect(focus.comeBack(rows: ["a", "b"]) == "b")
        focus.leave(from: "a", rows: ["a"])
        #expect(focus.comeBack(rows: []) == nil)
    }
}
