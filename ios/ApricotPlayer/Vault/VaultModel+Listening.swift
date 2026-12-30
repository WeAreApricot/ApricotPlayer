import AVFoundation

/// Listening without a download.
extension VaultModel {
    /// The list opens by itself while there is enough room under the daily limit. Later the listener decides.
    var opensEpisodesByItself: Bool { recentDownloads < VaultLimits.downloadsPerDay - 10 }

    func loadEpisodes(of title: VaultTitle) async {
        if case .loading = episodes[title.id] { return }
        if let package = cache.package(title.id) {
            if episodes[title.id] != .ready(package) { episodes[title.id] = .ready(package) }
            return
        }
        episodes[title.id] = .loading
        do {
            let package = try await package(title.id)
            episodes[title.id] = .ready(package)
            announce(String(localized: "Število naloženih epizod: \(package.entries.count)"))
        } catch {
            guard VaultError.isCancellation(error) == false else {
                episodes[title.id] = nil
                return
            }
            let failure = VaultError.from(error)
            episodes[title.id] = .failed(failure)
            forgetLogin(after: failure)
            announce(failure.localizedDescription)
        }
    }

    func media(for part: VaultPart) async throws -> (asset: AVURLAsset, isLocal: Bool) {
        if let file = cache.recording(part) {
            return (AVURLAsset(url: file, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]), true)
        }
        await prepare()
        do {
            return (try await stream(part), false)
        } catch {
            if VaultError.isCancellation(error) == false { forgetLogin(after: .from(error)) }
            throw error
        }
    }

    private func stream(_ part: VaultPart) async throws -> AVURLAsset {
        guard let member = part.member else {
            do {
                return try await open(part, entry: nil, length: nil)
            } catch VaultError.severalRecordings {
                // A film inside a package with nothing else is still one recording.
                let package = try await package(part.number)
                guard package.entries.count == 1 else { throw VaultError.severalRecordings }
                return try await open(part, entry: package.entries[0], length: package.length)
            }
        }
        for isFresh in [false, true] {
            if isFresh { cache.forgetPackage(part.number) }
            let package = try await package(part.number)
            guard let entry = package.entries.first(where: { $0.name == member }) else { continue }
            do {
                return try await open(part, entry: entry, length: package.length)
            } catch is VaultSpool.PackageChanged {
                continue
            }
        }
        throw VaultError.notFound
    }

    private func package(_ number: VaultTitle.ID) async throws -> VaultPackage {
        if let package = cache.package(number) { return package }
        let package = try await client.package(number) { [weak self] in try await self?.countDownload() }
        cache.save(package)
        return package
    }

    private func open(_ part: VaultPart, entry: VaultArchiveEntry?, length: Int64?) async throws -> AVURLAsset {
        let spool = VaultSpool(file: cache.newPartial(), entry: entry, packageLength: length) { [client, weak self] range in
            try await client.open(part.number, range) { [weak self] in try await self?.countDownload() }
        } completed: { [cache] file, info in
            cache.keep(file, as: part, fileExtension: info.fileExtension)
        }
        do {
            let info = try await spool.prepare()
            guard let asset = VaultLoader.asset(for: spool, info: info) else { throw VaultError.invalidPage }
            return asset
        } catch {
            await spool.close()
            throw error
        }
    }
}
