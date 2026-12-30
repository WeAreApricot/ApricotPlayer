/// The user's answers in the preview.
struct SyncDecision: Sendable {
    var choices: [SyncKey: SyncConflict.Choice] = [:]
    /// Deletions wait until the user allows them.
    var deleting = false

    subscript(choiceFor key: SyncKey) -> SyncConflict.Choice {
        get { choices[key] ?? .later }
        set { choices[key] = newValue }
    }
}
