/// What a notice, or a system notification, opens.
enum NoticeTarget: Hashable, Identifiable {
    case episode(String)
    case feed(String)
    case downloads

    var id: Self { self }
}
