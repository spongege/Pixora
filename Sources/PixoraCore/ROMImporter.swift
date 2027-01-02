import Foundation

/// Imports user-supplied ROM files, directories, ZIP archives, Inbox drops, and direct URLs into Pixora's managed library.
public struct ROMImporter: Sendable {
    private let paths: PixoraPaths
    private let store: LibraryStore

    public init(paths: PixoraPaths, store: LibraryStore) {
        self.paths = paths
        self.store = store
    }

    /// Automatically scans Pixora's `Inbox/` folder (accessible via Files app on iPhone or Finder on macOS)
    /// and imports any dropped ROMs or ZIP archives, removing processed Inbox files afterward.
    public func scanInbox() async -> ImportSummary {
        var summary = ImportSummary()
        do {
            try paths.ensureDirectoriesExist()
        } catch {
            return summary
        }

        await importItems([paths.inboxDirectory], into: &summary, consume: true)
        return summary
    }

    /// Downloads a ROM or ZIP archive from a direct HTTP/HTTPS URL and imports it.
    public func importFromRemoteURL(_ remoteURL: URL) async -> ImportSummary {
        var summary = ImportSummary()
        guard let scheme = remoteURL.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            summary.failed.append((fileName: remoteURL.absoluteString, reason: "Only http:// and https:// URLs are supported."))
            return summary
        }

        do {
            let (download, response) = try await URLSession.shared.download(from: remoteURL)
            defer { try? FileManager.default.removeItem(at: download) }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                summary.failed.append((fileName: remoteURL.lastPathComponent, reason: "Server returned HTTP \(http.statusCode)."))
                return summary
            }
            let suggestedName = response.suggestedFilename ?? remoteURL.lastPathComponent
            let fileName = suggestedName.isEmpty ? "downloaded_rom.zip" : suggestedName
            let data = try Data(contentsOf: download, options: .mappedIfSafe)
            await importPayload(data, fileName: fileName, into: &summary)
        } catch {
            summary.failed.append((fileName: remoteURL.lastPathComponent, reason: error.localizedDescription))
        }
        return summary
    }

    /// Imports an array of file or folder URLs (handling security-scoped access automatically).
    public func importURLs(_ urls: [URL], onFile: (@Sendable (String) async -> Void)? = nil) async -> ImportSummary {
        var summary = ImportSummary()
        do {
            try paths.ensureDirectoriesExist()
        } catch {
            summary.failed.append((fileName: "Storage", reason: error.localizedDescription))
            return summary
        }

        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
        await importItems(urls, into: &summary, onFile: onFile)
        return summary
    }

    /// Imports raw bytes of either a single ROM or a ZIP archive containing one or more ROMs.
    public func importUploadedBytes(_ data: Data, fileName: String) async -> ImportSummary {
        var summary = ImportSummary()
        do {
            try paths.ensureDirectoriesExist()
        } catch {
            summary.failed.append((fileName: fileName, reason: error.localizedDescription))
            return summary
        }
        await importPayload(data, fileName: fileName, into: &summary)
        return summary
    }

    /// Imports raw ROM bytes directly (useful for downloads, Wi-Fi upload, drag-and-drop, and tests).
    public func importData(_ data: Data, fileName: String) async throws -> (entry: GameEntry, isDuplicate: Bool) {
        try paths.ensureDirectoriesExist()
        if DiscSet.isManifest(fileName) { throw DiscSet.ReadError.needsCompanions }
        let meta = try ROMHeaderParser.parse(data: data, fileName: fileName)

        let ext = (fileName as NSString).pathExtension.lowercased()
        let resolvedExt = ext.isEmpty ? (meta.system.supportedExtensions.first ?? "rom") : ext
        let safeStem = sanitizeFileName((fileName as NSString).deletingPathExtension)
        let storedFileName = "\(meta.sha256.prefix(12))_\(safeStem).\(resolvedExt)"
        let relativePath = "\(meta.system.rawValue)/\(storedFileName)"

        let edition = ROMCatalog.match(system: meta.system, data: data)
        var entry = GameEntry(
            title: edition?.title ?? meta.cleanTitle,
            system: meta.system,
            romRelativePath: relativePath,
            originalFileName: fileName,
            sha256: meta.sha256,
            crc32: meta.crc32,
            fileSizeBytes: Int64(data.count),
            internalHeaderTitle: meta.internalHeaderTitle,
            hasBatteryRAM: meta.hasBatteryRAM,
            mapperInfo: meta.mapperInfo
        )
        entry.catalogFingerprint = edition?.fingerprint
        return try await store.insertROM(entry, data: data)
    }

    /// Repair only the selected library entry. Verify the entire source before touching its managed files.
    public func repair(_ game: GameEntry, from selected: URL) async throws {
        let scoped = selected.startAccessingSecurityScopedResource()
        defer { if scoped { selected.stopAccessingSecurityScopedResource() } }
        if DiscSet.isManifest(game.originalFileName) {
            let disc = try readDisc(at: selected.appendingPathComponent(game.originalFileName))
            guard disc.digest == game.sha256 else { throw RepairError.differentEdition }
            _ = try await store.insertDiscSet(disc)
        } else {
            let data = try Data(contentsOf: selected, options: .mappedIfSafe)
            guard ROMHeaderParser.sha256Hex(of: data) == game.sha256 else { throw RepairError.differentEdition }
            _ = try await store.insertROM(game, data: data)
        }
    }

    private enum RepairError: LocalizedError {
        case differentEdition
        var errorDescription: String? { "That selection is a different edition. Choose the original game or disc folder." }
    }

    private func readDisc(at url: URL) throws -> DiscSet {
        let root = url.deletingLastPathComponent()
        let base = root.resolvingSymlinksInPath().path + "/"
        return try DiscSet(entryName: url.lastPathComponent) { name in
            let file = root.appendingPathComponent(name)
            guard file.resolvingSymlinksInPath().path.hasPrefix(base),
                  (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  let data = try? Data(contentsOf: file, options: .mappedIfSafe) else {
                throw DiscSet.ReadError.missing(name)
            }
            return data
        }
    }

    private func importItems(_ urls: [URL], into summary: inout ImportSummary, consume: Bool = false,
                             onFile: (@Sendable (String) async -> Void)? = nil) async {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        let extensions = ConsoleSystem.allSupportedExtensions
        var candidates = Set<URL>()
        for url in urls {
            do {
                let props = try url.resourceValues(forKeys: keys)
                guard props.isSymbolicLink != true else { continue }
                if props.isDirectory != true {
                    candidates.insert(url.standardizedFileURL)
                    continue
                }
                guard let contents = fm.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { continue }
                for case let child as URL in contents {
                    let values = try child.resourceValues(forKeys: keys)
                    guard values.isSymbolicLink != true, values.isRegularFile == true else { continue }
                    let ext = child.pathExtension.lowercased()
                    if extensions.contains(ext) || ext == "bin" {
                        candidates.insert(child.standardizedFileURL)
                    }
                }
            } catch {
                summary.failed.append((url.lastPathComponent, error.localizedDescription))
            }
        }
        let ordered = candidates.sorted { $0.path < $1.path }
        let manifests = ordered.filter { DiscSet.isManifest($0.lastPathComponent) }
        let roots = manifests.filter { $0.pathExtension.lowercased() == "m3u" } +
            manifests.filter { $0.pathExtension.lowercased() == "cue" }
        var discFiles = Set<URL>()
        var complete = true
        for url in roots where !discFiles.contains(url) {
            await onFile?(url.lastPathComponent)
            do {
                let root = url.deletingLastPathComponent()
                let disc = try readDisc(at: url)
                summary.add(try await store.insertDiscSet(disc))
                discFiles.formUnion(disc.files.keys.map { root.appendingPathComponent($0).standardizedFileURL })
            } catch {
                complete = false
                summary.failed.append((url.lastPathComponent, error.localizedDescription))
            }
        }
        for url in ordered where !discFiles.contains(url) && !DiscSet.isManifest(url.lastPathComponent) {
            await onFile?(url.lastPathComponent)
            let failures = summary.failed.count
            let processed = summary.totalProcessed
            await importSingleFile(url, into: &summary)
            if consume, failures == summary.failed.count, summary.totalProcessed > processed {
                try? fm.removeItem(at: url)
            }
        }
        if consume && complete {
            for file in discFiles { try? fm.removeItem(at: file) }
        }
    }

    private func importSingleFile(_ url: URL, into summary: inout ImportSummary) async {
        do {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            await importPayload(data, fileName: url.lastPathComponent, into: &summary)
        } catch {
            summary.failed.append((fileName: url.lastPathComponent, reason: error.localizedDescription))
        }
    }

    private func importPayload(_ data: Data, fileName: String, into summary: inout ImportSummary) async {
        let ext = (fileName as NSString).pathExtension.lowercased()
        do {
            if ext == "zip" {
                let entries = try ZipExtractor.extractEntries(from: data)
                var byPath: [String: Data] = [:]
                for entry in entries {
                    guard byPath.updateValue(entry.data, forKey: entry.relativePath) == nil else {
                        throw ZipExtractorError.invalidArchive
                    }
                }
                let manifests = entries.filter { DiscSet.isManifest($0.fileName) }
                let ordered = manifests.filter { $0.fileName.lowercased().hasSuffix(".m3u") } +
                    manifests.filter { $0.fileName.lowercased().hasSuffix(".cue") }
                var consumed = Set<String>()
                let before = summary.totalProcessed
                for entry in ordered where !consumed.contains(entry.relativePath) {
                    do {
                        let parent = (entry.relativePath as NSString).deletingLastPathComponent
                        let prefix = parent.isEmpty ? "" : parent + "/"
                        let disc = try DiscSet(entryName: entry.fileName) { name in
                            guard let data = byPath[prefix + name] else { throw DiscSet.ReadError.missing(name) }
                            return data
                        }
                        summary.add(try await store.insertDiscSet(disc))
                        consumed.formUnion(disc.files.keys.map { prefix + $0 })
                    } catch {
                        summary.failed.append((entry.fileName, error.localizedDescription))
                    }
                }
                for entry in entries where !consumed.contains(entry.relativePath) && !DiscSet.isManifest(entry.fileName) {
                    let ext = (entry.fileName as NSString).pathExtension.lowercased()
                    guard ConsoleSystem.detect(fileExtension: ext, headerData: entry.data) != nil else { continue }
                    do {
                        summary.add(try await importData(entry.data, fileName: entry.fileName))
                    } catch {
                        summary.failed.append((entry.fileName, error.localizedDescription))
                    }
                }
                if summary.totalProcessed == before {
                    summary.failed.append((fileName, "No supported ROM found inside ZIP archive."))
                }
            } else {
                summary.add(try await importData(data, fileName: fileName))
            }
        } catch {
            summary.failed.append((fileName: fileName, reason: error.localizedDescription))
        }
    }

    private func sanitizeFileName(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let filtered = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let collapsed = String(filtered)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "_")
        let prefix = String(collapsed.prefix(48))
        return prefix.isEmpty ? "rom" : prefix
    }
}
