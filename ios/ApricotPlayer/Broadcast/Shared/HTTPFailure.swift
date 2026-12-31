/// Why a request failed. It never carries the address, which may hold a login.
enum HTTPFailure: Error, Equatable {
    case connection
    case status(Int)
    case tooLarge
    /// The rule of the source does not allow this HTTP address.
    case insecure
    /// A secure server wanted to send the login on over HTTP.
    case insecureRedirect
}
