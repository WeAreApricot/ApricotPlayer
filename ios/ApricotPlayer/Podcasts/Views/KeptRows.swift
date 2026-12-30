/// Rows already shown stay on the screen until the filter or the query changes, even when an action
/// means they no longer match. VoiceOver then always has the row to return to.
struct KeptRows<Key: Hashable> {
    private var key: Key?
    private var ids: Set<String> = []

    func ids(for key: Key) -> Set<String> { self.key == key ? ids : [] }

    mutating func show(_ shown: [String], for key: Key) {
        if self.key != key { ids = [] }
        self.key = key
        ids.formUnion(shown)
    }

    mutating func forget() {
        key = nil
        ids = []
    }
}
