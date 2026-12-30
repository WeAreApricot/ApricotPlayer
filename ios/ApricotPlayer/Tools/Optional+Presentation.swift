extension Optional {
    /// Lets an alert be driven by an optional message without a separate Boolean.
    var isPresent: Bool {
        get { self != nil }
        set { if !newValue { self = nil } }
    }
}
