import SwiftUI

struct TrackToolDestination: View {
    let route: TrackToolRoute

    var body: some View {
        switch route.tool {
        case .clip: ClipView(track: route.track)
        case .effects: EffectsView(track: route.track)
        case .transcript: TranscriptView(track: route.track)
        case .convert: ConverterView(tracks: [route.track])
        }
    }
}
