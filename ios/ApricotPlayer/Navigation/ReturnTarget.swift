struct ReturnTarget<ID: Hashable> {
    let source: ID
    let before: [ID]
    let after: [ID]

    init(source: ID, order: [ID]) {
        self.source = source
        if let index = order.firstIndex(of: source) {
            before = order[..<index].reversed()
            after = Array(order.dropFirst(index + 1))
        } else {
            before = []
            after = []
        }
    }

    func resolve(in order: [ID]) -> ID? {
        let remaining = Set(order)
        if remaining.contains(source) { return source }
        return after.first(where: remaining.contains) ?? before.first(where: remaining.contains) ?? order.first
    }
}
