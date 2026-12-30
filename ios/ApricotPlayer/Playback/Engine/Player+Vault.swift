import AVFoundation

/// Recordings from AudioVault that are not on the device.
extension Player {
    /// `nil` for a downloaded recording, which opens like any other file.
    func streamedVaultPart(of track: Track) -> VaultPart? {
        guard let part = VaultPart(track) else { return nil }
        let url = library.resolvedURL(for: track)
        return url.isFileURL && FileManager.default.isReadableFile(atPath: url.path(percentEncoded: false)) ? nil : part
    }

    func openVault(_ part: VaultPart) {
        let generation = generation
        prepareTask = Task {
            do {
                let media = try await vault.media(for: part)
                guard !Task.isCancelled, generation == self.generation else { return }
                openAsset(media.asset, isLocal: media.isLocal)
            } catch {
                guard !Task.isCancelled, generation == self.generation else { return }
                fail(text: VaultError.from(error).localizedDescription)
            }
        }
    }

    /// The reason that the system player does not know.
    var vaultFailure: VaultError? {
        guard let failure = VaultLoader.failure(of: engine.currentItem?.asset) else { return nil }
        vault.forgetLogin(after: failure)
        return failure
    }
}
