import Foundation
import Testing
@testable import ApricotPlayer

struct ToolTextTests {
    @Test(arguments: [(0.0, "0:00"), (62.5, "1:02,5"), (3_723, "1:02:03"), (59.96, "1:00")])
    func formatsClockTime(seconds: Double, text: String) {
        #expect(ClockTimeFormat().format(seconds) == text)
    }

    @Test(arguments: [("1:02:03,5", 3_723.5), ("90", 90), ("2:05.25", 125.25)])
    func parsesClockTime(text: String, seconds: Double) throws {
        #expect(try ClockTimeParser().parse(text) == seconds)
    }

    @Test(arguments: ["", "1:", "a", "1:2:3:4", "-5", "inf"])
    func rejectsInvalidClockTime(text: String) {
        #expect(throws: (any Error).self) { try ClockTimeParser().parse(text) }
    }

    @Test func speaksSlovenianAmounts() {
        #expect(ToolText.decibels(1) == "plus 1 decibel")
        #expect(ToolText.decibels(-2) == "minus 2 decibela")
        #expect(ToolText.decibels(4) == "plus 4 decibeli")
        #expect(ToolText.decibels(12) == "plus 12 decibelov")
        #expect(ToolText.files(101) == "101 datoteka")
        #expect(ToolText.spokenTime(0).contains("0"))
        #expect(ToolText.spokenTime(62).contains("minut"))
    }
}
