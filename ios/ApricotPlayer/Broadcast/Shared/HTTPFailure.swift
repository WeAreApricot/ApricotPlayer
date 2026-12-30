/// Why a request failed. It never carries the address, which may hold a login.
enum HTTPFailure: Error, Equatable {
    case connection
    case status(Int)
    case tooLarge
}
