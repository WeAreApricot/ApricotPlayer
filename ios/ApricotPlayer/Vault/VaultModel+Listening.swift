import AVFoundation

/// Listening without a download.
extension VaultModel {
    /// The list opens by itself while there is enough room under the daily limit. Later the listener decides.
    var opensEpisodesByItself: Bool { recentDownloads < VaultLimits.downloadsPerDay - 10 }

    /// Opens the list with its screen. One that failed waits for the listener.
    func showEpisodes(of title: VaultTitle) async {
        if case .failed = episodes[title.id] { return }
        if episodes[title.id] == .single || cache.recording(VaultPart(number: title.id)) != nil {
            episodes[title.id] = .single
            return
        }
        guard opensEpisodesByItself || cache.package(title.id) != nil else { return }
        await loadEpisodes(of: title)
    }

    /// Leaving the screen does not stop the request, because it already counts.
    func loadEpisodes(of title: VaultTitle) async {
        if let task = episodeTasks[title.id] { return await task.value }
        let task = Task { await updateEpisodes(of: title) }
        episodeTasks[title.id] = task
        await task.value
        episodeTasks[title.id] = nil
    }

    private func updateEpisodes(of title: VaultTitle) async {
        let known = cache.package(title.id)
        if let known {
            if episodes[title.id] != .ready(known.list) { episodes[title.id] = .ready(known.list) }
            let hasTried = episodeUpdates[title.id].map { Date.now.timeIntervalSince($0) < 60 * 60 } ?? false
            guard known.isFresh == false, hasTried == false, opensEpisodesByItself else { return }
            episodeUpdates[title.id] = .now
        } else {
            episodes[title.id] = .loading
        }
        do {
            let package = try await requestPackage(title.id)
            if known == nil { announce(String(localized: "Število naloženih epizod: \(package.entries.count)")) }
        } catch is VaultClient.SingleRecording {
            cache.forgetPackage(title.id)
            episodes[title.id] = .single
            if known == nil { announce(String(localized: "Število naloženih epizod: \(1)")) }
        } catch {
            // The earlier list stays when a newer one does not come.
            guard known == nil else { return }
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
            if let known = cache.package(part.number) {
                do {
                    return try await openOnly(of: known.list, as: part)
                } catch is VaultSpool.PackageChanged {
                    cache.forgetPackage(part.number)
                }
            }
            do {
                return try await open(part, entry: nil, package: nil)
            } catch VaultError.severalRecordings {
                return try await openOnly(of: requestPackage(part.number), as: part)
            }
        }
        if let known = cache.package(part.number)?.list, let entry = known.entries.first(where: { $0.name == member }) {
            do {
                return try await open(part, entry: entry, package: known)
            } catch is VaultSpool.PackageChanged {
                // The list is old. A new one shows whether the episode is still there.
            }
        }
        let package = try await requestPackage(part.number)
        guard let entry = package.entries.first(where: { $0.name == member }) else { throw VaultError.notFound }
        return try await open(part, entry: entry, package: package)
    }

    /// A film inside a package with nothing else is still one recording.
    private func openOnly(of package: VaultPackage, as part: VaultPart) async throws -> AVURLAsset {
        guard package.entries.count == 1 else { throw VaultError.severalRecordings }
        return try await open(part, entry: package.entries[0], package: package)
    }

    private func requestPackage(_ number: VaultTitle.ID) async throws -> VaultPackage {
        let package = try await client.package(number) { [weak self] event in try await self?.meter(event) }
        cache.save(package)
        // A screen with the old list shows the new one.
        episodes[number] = .ready(package)
        return package
    }

    private func open(_ part: VaultPart, entry: VaultArchiveEntry?, package: VaultPackage?) async throws -> AVURLAsset {
        // The previous player may only now be letting go of the same recording.
        await spools[part]?.value?.close()
        let partial = entry == nil ? cache.takePartial(part) : nil
        let spool = VaultSpool(
            file: partial?.file ?? cache.newPartial(), entry: entry, package: package.map { ($0.length, $0.version) }, partial: partial?.partial
        ) { [client, weak self] range in
            try await client.open(part.number, range) { [weak self] event in try await self?.meter(event) }
        } completed: { [cache] file, info in
            cache.keep(file, as: part, fileExtension: info.fileExtension)
        } interrupted: { [cache] file, partial in
            cache.keep(file, as: part, partial: partial)
        }
        spools = spools.filter { $0.value.value != nil }
        spools[part] = WeakSpool(value: spool)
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

struct WeakSpool { weak var value: VaultSpool? }
