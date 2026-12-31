import SwiftUI

struct OutputSection: View {
    @Bindable var sound: SoundSettings

    var body: some View {
        Section {
            Toggle("Samodejno izravnaj glasnost", isOn: $sound.value.evensVolume)
            Toggle("Predvajaj kot mono", isOn: $sound.value.isMono)
            BalanceControl(balance: $sound.value.balance)
            if sound.canProcess == false {
                Text("Pri trenutni vsebini te možnosti ne delujejo, ker iOS pri tokovih HLS aplikaciji ne da dekodiranega zvoka.")
            } else if sound.canProcess == true, !sound.isStereo, sound.value.balance != 0 {
                Text("Trenutni posnetek ni stereo, zato ravnovesje nanj ne vpliva.")
            }
        } header: {
            Text("Izhod zvoka")
        } footer: {
            Text("Izravnava dvigne tihe dele, zniža glasne in prepreči popačenje.")
        }
    }
}
