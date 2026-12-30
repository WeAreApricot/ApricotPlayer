import SwiftUI
import UIKit

@MainActor @Observable
final class ShareModel {
    enum Phase: Equatable {
        case reading, ready, saving
        /// Nothing can be saved. The text says why.
        case refused(String)
    }

    private(set) var phase = Phase.reading
    private(set) var titles: [String] = []
    /// How many offered things are left out.
    private(set) var skipped = 0
    /// Why the last attempt to save failed. The choices stay available.
    private(set) var failure: String?
    /// Saved for good. Only the confirmation is left, and then the sheet closes itself.
    private(set) var isCommitted = false

    @ObservationIgnored private let items: [NSExtensionItem]
    @ObservationIgnored private let close: () -> Void
    @ObservationIgnored private var sources: [ShareSource] = []
    @ObservationIgnored private var saving: Task<Void, Never>?

    init(items: [NSExtensionItem], close: @escaping () -> Void) {
        self.items = items
        self.close = close
    }

    func read() async {
        guard phase == .reading, sources.isEmpty else { return }
        var refusal: SharedLink.Refusal?
        for item in items {
            for provider in item.attachments ?? [] {
                if let type = provider.mediaType {
                    let name = (provider.suggestedName as NSString?)?.deletingPathExtension ?? ""
                    sources.append(.file(provider, type: type, title: name.isEmpty ? String(localized: "Deljeni posnetek") : name))
                } else if let url = await provider.webAddress() {
                    do {
                        try SharedLink.check(url)
                        sources.append(.link(url, title: title(of: url, in: item)))
                    } catch {
                        refusal = error
                        skipped += 1
                    }
                }
            }
        }
        titles = sources.map(\.title)
        if !sources.isEmpty {
            phase = .ready
        } else {
            phase = .refused(refusal.map { String(localized: $0.explanation) }
                ?? String(localized: "Tukaj ni zvoka, videa ali povezave, ki bi jo ApricotPlayer lahko shranil."))
        }
    }

    func save(_ action: SharedBatch.Action) {
        guard phase == .ready else { return }
        phase = .saving
        failure = nil
        saving = Task { await write(action) }
    }

    /// Closing during a copy leaves nothing behind.
    func cancel() {
        guard !isCommitted else { return }
        saving?.cancel()
        close()
    }

    private func write(_ action: SharedBatch.Action) async {
        var draft: ShareInbox.Draft?
        do {
            guard let inbox = ShareInbox.current else { throw CocoaError(.fileNoSuchFile) }
            let started = try inbox.begin()
            draft = started
            var contents: [SharedBatch.Content] = []
            for (number, source) in sources.enumerated() {
                switch source {
                case .link(let url, let title):
                    contents.append(.init(title: title, link: url))
                case .file(let provider, let type, let title):
                    let name = try await provider.copy(type, into: started, number: number)
                    contents.append(.init(title: title, fileName: name))
                }
                try Task.checkCancellation()
            }
            try inbox.commit(started, action: action, contents: contents)
            isCommitted = true
        } catch {
            draft?.discard()
            guard !Task.isCancelled else { return }
            failure = String(localized: "Shranjevanje ni uspelo. Preveri prostor na iPhonu in poskusi znova.")
            phase = .ready
            return
        }
        await confirm(action)
        close()
    }

    /// The sheet closes itself, so it first lets VoiceOver finish the only confirmation.
    private func confirm(_ action: SharedBatch.Action) async {
        guard UIAccessibility.isVoiceOverRunning else { return }
        let text = switch action {
        case .later: String(localized: "Shranjeno za pozneje")
        case .library: String(localized: "Shranjeno v knjižnico")
        case .play: String(localized: "Pripravljeno za predvajanje")
        }
        var message = AttributedString(text)
        message.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(message).post()
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for await _ in NotificationCenter.default.notifications(named: UIAccessibility.announcementDidFinishNotification).map({ _ in true }) { return }
            }
            group.addTask { try? await Task.sleep(for: .seconds(3)) }
            await group.next()
            group.cancelAll()
        }
    }

    /// Browsers offer the page title next to the address.
    private func title(of url: URL, in item: NSExtensionItem) -> String {
        let offered = [item.attributedTitle?.string, item.attributedContentText?.string].compactMap(\.self)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && !$0.contains("://") && $0.count <= 200 }
        let name = url.lastPathComponent
        return offered ?? (name.isEmpty || name == "/" ? url.host() ?? "" : name)
    }
}
