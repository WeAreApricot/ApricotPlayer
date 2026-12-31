enum LoadPhase: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}
