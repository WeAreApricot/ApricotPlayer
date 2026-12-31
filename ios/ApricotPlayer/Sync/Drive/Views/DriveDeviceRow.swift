import SwiftUI

struct DriveDeviceRow: View {
    let device: DriveDevice
    let isMine: Bool

    var body: some View {
        VStack(alignment: .leading) {
            Text(device.name).font(.headline)
            if isMine { Text("Ta iPhone") }
            if !device.approved { Text("Čaka na odobritev") }
            Group {
                Text("\(device.systemName), različica \(device.version)")
                Text("Zadnja sinhronizacija \(device.last, format: .dateTime.day().month().hour().minute())")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}
