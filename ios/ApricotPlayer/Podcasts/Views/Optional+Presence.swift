extension Optional {
    /// Binds an optional message to an alert; dismissing the alert clears the message.
    var hasPodcastValue: Bool {
        get { self != nil }
        set { if !newValue { self = nil } }
    }
}
