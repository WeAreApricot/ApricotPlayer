import Foundation
import Testing
@testable import ApricotPlayer

struct JSONTextTests {
    @Test("Numbers and text come back unchanged", arguments: [
        "5.0", "5", "-0.0", "0.1234567890123456", "18446744073709551615", "1735489200.123", #""a\"\\\n\u0001č😀/""#,
        "true", "null", "[]", "{}",
    ])
    func roundTrip(text: String) throws {
        #expect(String(decoding: JSONText.data(try JSONText.parse(Data(text.utf8))), as: UTF8.self) == text)
    }

    @Test func readsEscapesAndNesting() throws {
        let value = try JSONText.parse(Data(#" { "a" : [ 1 , 1.0 , "\ud83d\ude00\/" ] , "b" : { } } "#.utf8))
        #expect(value == .object(["a": .array([.integer(1), .number(1), .string("😀/")]), "b": .object([:])]))
    }

    @Test("Damaged files are refused", arguments: [
        "", "[", "[1,]", "{\"a\"}", "[1] 2", "\"\\ud800\"", "tru", "\"a\nb\"", "1e999", String(repeating: "[", count: 200),
    ])
    func damaged(text: String) {
        #expect(throws: (any Error).self) { try JSONText.parse(Data(text.utf8)) }
    }
}
