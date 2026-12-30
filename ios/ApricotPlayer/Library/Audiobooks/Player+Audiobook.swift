import Foundation

/// Audiobook mode: times count within the chapter, and Previous and Next move by chapter.
/// Bookmarks and the saved position still use the time of the whole recording.
extension Player {
    /// The chapter whose times are shown.
    var shownChapter: Chapter? { isAudiobookMode ? currentChapter : nil }

    var shownDuration: Double? {
        guard let chapter = shownChapter else { return duration }
        return max(min(chapter.end, duration ?? chapter.end) - chapter.start, 0)
    }

    var shownElapsed: Double {
        guard let chapter = shownChapter else { return elapsed }
        return min(max(elapsed - chapter.start, 0), shownDuration ?? 0)
    }

    /// Takes a time as it is shown. Inside a chapter it never lands in the next one.
    func seekShown(to seconds: Double) {
        guard let chapter = shownChapter, let length = shownDuration else {
            seek(to: seconds)
            return
        }
        seek(to: chapter.start + min(max(seconds, 0), max(length - 0.1, 0)))
    }

    var hasNextChapter: Bool { isAudiobookMode && !chapters.isEmpty && currentChapterID != chapters.last?.id }

    /// Returns false when only another recording can follow.
    func moveToNextChapter() -> Bool {
        guard canSeek, hasNextChapter else { return false }
        nextChapter()
        announceChapter()
        return true
    }

    /// Returns to the start of the chapter first, then to the preceding one.
    func moveToPreviousChapter() -> Bool {
        guard canSeek, let chapter = shownChapter else { return false }
        guard elapsed - chapter.start > 3 || chapter.id != chapters.first?.id else { return false }
        previousChapter()
        announceChapter()
        return true
    }

    private func announceChapter() {
        if let title = currentChapter?.title { announce(title) }
    }
}
