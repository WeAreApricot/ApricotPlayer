import SwiftUI

extension View {
    /// Explains a failed action. VoiceOver focus returns to where it was.
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("Dejanje ni uspelo", item: message) { _ in
            Button("V redu") {}
        } message: { text in
            Text(text)
        }
    }
}
