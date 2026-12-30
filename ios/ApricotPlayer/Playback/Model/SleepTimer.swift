import Foundation

enum SleepTimer: Equatable, Sendable {
    case off
    case until(Date)
    case endOfTrack
    case endOfChapter(stopAt: Double)
}
