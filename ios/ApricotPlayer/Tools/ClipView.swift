import SwiftUI

struct ClipView: View {
    let track: Track
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    @Environment(Player.self) private var player
    @State private var center = ExportCenter.shared
    @State private var start: Double
    @State private var end: Double
    @State private var duration: Double?
    @State private var step = 1.0
    @State private var format = AudioExportFormat.aac
    @State private var quality = AudioExportQuality.standard
    @State private var errorMessage: String?
    @State private var preview: Task<Void, Never>?

    init(track: Track, start: Double = 0, end: Double? = nil) {
        self.track = track
        _start = State(initialValue: start)
        _end = State(initialValue: end ?? 0)
    }

    var body: some View {
        Form {
            Section {
                Text(track.title)
                    .font(.headline)
                if let duration {
                    LabeledContent("Trajanje posnetka") {
                        Text(ToolText.clock(duration))
                            .accessibilityLabel(ToolText.spokenTime(duration))
                    }
                } else if let errorMessage {
                    Text(errorMessage)
                } else {
                    ProgressView("Odpiram posnetek")
                }
            }
            if let duration {
                TimePointSection(
                    title: "Začetek odlomka", useCurrentTitle: "Začni pri trenutnem položaju",
                    seconds: $start, range: 0...duration, step: step,
                    isPositionAvailable: player.current?.id == track.id, currentPosition: { player.elapsed }
                )
                TimePointSection(
                    title: "Konec odlomka", useCurrentTitle: "Končaj pri trenutnem položaju",
                    seconds: $end, range: 0...duration, step: step,
                    isPositionAvailable: player.current?.id == track.id, currentPosition: { player.elapsed }
                )
                Section {
                    Picker("Korak prilagajanja", selection: $step) {
                        Text("Desetinka sekunde").tag(0.1)
                        Text("1 sekunda").tag(1.0)
                        Text("10 sekund").tag(10.0)
                    }
                    if end > start {
                        LabeledContent("Dolžina odlomka") {
                            Text(ToolText.clock(end - start))
                                .accessibilityLabel(ToolText.spokenTime(end - start))
                        }
                    } else {
                        Text(AudioToolError.invalidRange.localizedDescription)
                    }
                    Button("Poslušaj odlomek", systemImage: "play", action: playClip)
                        .disabled(end <= start)
                    Button("Poslušaj zadnje tri sekunde", systemImage: "forward.end", action: playEnding)
                        .disabled(end <= start)
                }
                ExportOptionsSection(format: $format, quality: $quality)
                Section {
                    Button("Izvozi odlomek", systemImage: "scissors", action: export)
                        .disabled(center.isRunning || end <= start)
                }
            }
            ExportStatusSection()
        }
        .navigationTitle("Izreži odlomek")
        .task(loadDuration)
        .onDisappear { preview?.cancel() }
    }

    private func loadDuration() async {
        guard duration == nil else { return }
        guard let url = LocalAudio.url(for: track, library: library, downloads: downloads) else {
            errorMessage = AudioToolError.unreadable.localizedDescription
            return
        }
        do {
            let length = try await AudioExporter.duration(of: url)
            start = min(start, length)
            end = end > 0 ? min(end, length) : length
            duration = length
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func playClip() {
        play(from: start)
    }

    private func playEnding() {
        play(from: max(start, end - 3))
    }

    private func play(from position: Double) {
        preview?.cancel()
        player.play(track, at: position)
        let limit = end
        preview = Task {
            // Wait until the new position is in effect before watching for the end.
            var hasStarted = false
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, player.current?.id == track.id else { return }
                if player.elapsed >= position - 0.5, player.elapsed < limit { hasStarted = true }
                if hasStarted, player.elapsed >= limit {
                    player.stop()
                    return
                }
            }
        }
    }

    private func export() {
        guard let source = LocalAudio.url(for: track, library: library, downloads: downloads) else {
            errorMessage = AudioToolError.unreadable.localizedDescription
            return
        }
        let range = "\(ToolText.clock(start))–\(ToolText.clock(end))".replacing(":", with: ".")
        let request = ExportRequest(
            source: source,
            directory: ToolStorage.clips,
            title: "\(track.title), \(range)",
            subtitle: track.subtitle,
            start: start,
            end: end,
            format: format,
            quality: quality
        )
        center.start(library: library) { [request] }
    }
}
