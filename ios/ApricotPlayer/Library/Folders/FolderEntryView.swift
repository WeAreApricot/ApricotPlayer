import SwiftUI

/// The screen of a subfolder or a CUE sheet.
struct FolderEntryView: View {
    let entry: FolderEntry

    var body: some View {
        if entry.kind == .sheet { FolderSheetView(location: entry.location) } else { FolderView(location: entry.location) }
    }
}
