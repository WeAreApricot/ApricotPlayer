import Foundation

enum RemoteCommand: Sendable {
    case play, pause, toggle, stop, next, previous, skipForward, skipBack
    case seek(Double)
    case rate(Double)
}
