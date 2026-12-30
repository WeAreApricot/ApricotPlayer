/// A recognized piece of text with its place in the recording.
struct SpokenWord: Equatable, Sendable {
    var text: String
    var start: Double
    var end: Double
}
