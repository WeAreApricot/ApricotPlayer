import SwiftUI
import UniformTypeIdentifiers

struct IPTVSourceEditor: View {
    private enum FileTarget { case playlist, guide }

    let source: IPTVSource?
    @Environment(\.dismiss) private var dismiss
    @State private var draft = IPTVDraft()
    @State private var isLoaded = false
    @State private var fileTarget = FileTarget.playlist
    @State private var isChoosingFile = false
    @State private var errorMessage: String?
    @State private var isAskingForHTTP = false

    private static let types: [UTType] = [.m3uPlaylist, .xml, .gzip, .text, .data]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ime vira", text: $draft.name)
                    Picker("Vrsta vira", selection: $draft.kind) {
                        ForEach(IPTVSourceKind.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section {
                    switch draft.kind {
                    case .playlist:
                        IPTVAddressField(
                            title: "Naslov seznama", chooseTitle: "Izberi datoteko seznama", address: $draft.secret.address,
                            bookmark: $draft.secret.playlistBookmark, fileName: draft.playlistFile, choose: { choose(.playlist) })
                    case .xtream:
                        IPTVPrivateField(title: "Naslov strežnika", text: $draft.secret.address).keyboardType(.URL)
                        IPTVPrivateField(title: "Uporabniško ime", text: $draft.secret.username).textContentType(.username)
                        SecureField("Geslo", text: $draft.secret.password).textContentType(.password)
                    case .stalker:
                        IPTVPrivateField(title: "Naslov portala", text: $draft.secret.address).keyboardType(.URL)
                        IPTVPrivateField(title: "Naslov MAC portala, na primer 00:1A:79:00:00:00", text: $draft.secret.mac)
                    }
                } header: {
                    Text(draft.kind.title)
                } footer: {
                    Text("Naslov in prijava se shranita samo v obroč ključev tega iPhona.")
                }
                if draft.secret.isHTTPAnswered {
                    Section {
                        Toggle("Dovoli nezaščiteno povezavo HTTP", isOn: $draft.secret.allowsHTTPChoice)
                    } footer: {
                        Text("Pri povezavi HTTP je uporabniško ime, geslo in to, kar predvajaš, mogoče prebrati v omrežju.")
                    }
                }
                Section("Programski vodnik, neobvezno") {
                    if draft.kind == .xtream, draft.secret.guideAddress.isEmpty, draft.secret.guideBookmark == nil {
                        Toggle("Uporabi ponudnikov vodnik", isOn: $draft.secret.usesProviderGuide)
                    }
                    IPTVAddressField(
                        title: "Naslov vodnika XMLTV", chooseTitle: "Izberi datoteko vodnika", address: $draft.secret.guideAddress,
                        bookmark: $draft.secret.guideBookmark, fileName: draft.guideFile, choose: { choose(.guide) })
                }
            }
            .httpConsentAlert(isPresented: $isAskingForHTTP) { if $0 { allowHTTP() } }
            .navigationTitle(source == nil ? "Dodaj vir" : "Uredi vir")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Prekliči") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Shrani", action: save) }
            }
            .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: Self.types, onCompletion: chosen)
            .errorAlert($errorMessage)
            .task(load)
        }
    }

    private func load() async {
        guard !isLoaded else { return }
        isLoaded = true
        do {
            draft = try IPTVStore.shared.draft(of: source)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func choose(_ target: FileTarget) {
        fileTarget = target
        isChoosingFile = true
    }

    private func chosen(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let hasAccess = url.startAccessingSecurityScopedResource()
            defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
            let bookmark = try url.bookmarkData()
            switch fileTarget {
            case .playlist: (draft.secret.playlistBookmark, draft.playlistFile) = (bookmark, url.lastPathComponent)
            case .guide: (draft.secret.guideBookmark, draft.guideFile) = (bookmark, url.lastPathComponent)
            }
        } catch {
            errorMessage = String(localized: "Izbrane datoteke ni bilo mogoče odpreti.")
        }
    }

    private func save() {
        do {
            try IPTVStore.shared.save(draft, replacing: source)
            BroadcastAnnouncement.post(String(localized: "Vir IPTV je shranjen."))
            dismiss()
        } catch StreamError.insecure {
            isAskingForHTTP = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func allowHTTP() {
        draft.secret.answerHTTP(true)
        save()
    }
}
