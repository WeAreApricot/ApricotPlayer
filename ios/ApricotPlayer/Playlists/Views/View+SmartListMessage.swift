import SwiftUI

extension View {
    func smartListMessage(_ store: SmartListStore) -> some View {
        modifier(SmartListMessage(store: store))
    }
}
