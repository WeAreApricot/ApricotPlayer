/// A screen to open and the row it was opened from.
struct ScreenRoute<Destination: Hashable>: Hashable, Identifiable {
    let destination: Destination
    let origin: String

    var id: Self { self }
}
