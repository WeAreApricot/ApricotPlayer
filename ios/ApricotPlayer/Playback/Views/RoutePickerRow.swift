import SwiftUI

struct RoutePickerRow: View {
    var body: some View {
        HStack {
            Text("Izhod zvoka")
                .accessibilityHidden(true)
            Spacer()
            RoutePicker()
                .frame(width: 44, height: 44)
        }
    }
}
