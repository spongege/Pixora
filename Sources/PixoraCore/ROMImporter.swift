import Foundation

/// Imports user-supplied ROM files, directories, and ZIP archives into Pixora's managed library.
public struct ROMImporter: Sendable {
    private let paths: PixoraPaths
    private let store: LibraryStore

    public init(paths: PixoraPaths, store: LibraryStore) {
        self.paths = paths
        self.store = store
    }

    /// Imports an array of file or folder URLs (handling security-scoped access automatically).
    public func importURLs(_ urls: [URL]) async -> ImportSummary {
        var summary = ImportSummary()
        do {
            try paths.ensureDirectoriesExist()
        } catch {
            summary.failed.append((fileName: "Storage", reason: error.localizedDescription))
            return summary
        }

        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }

            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
                summary.failed.append((fileName: url.lastPathComponent, reason: "File not found."))
                continue
            }

            if isDir.boolValue {
                await importDirectory(url, into: &summary)
            } else {
                await importSingleFile(url, into: &summary)
            }
        }
        return summary
    }

    /// Imports raw ROM bytes directly (useful for downloads, drag-and-drop, and tests).
    public func importData(_ data: Data, fileName: String) async throws -> (entry: GameEntry, isDuplicate: Bool) {
        try paths.ensureDirectoriesExist()
        let meta = try ROMHeaderParser.parse(data: data, fileName: fileName)

        if let existing = await store.game(sha256: meta.sha256) {
            return (existing, true)
        }

        let ext = (fileName as NSString).pathExtension.lowercased()
        let resolvedExt = ext.isEmpty ? (meta.system.supportedExtensions.first ?? "rom") : ext
        let safeStem = sanitizeFileName((fileName as NSString).deletingPathExtension)
        let storedFileName = "\(meta.sha256.prefix(12))_\(safeStem).\(resolvedExt)"
        let relativePath = "\(meta.system.rawValue)/\(storedFileName)"
        let destURL = paths.romsDirectory.appendingPathComponent(relativePath)

        try data.write(to: destURL, options: .atomic)

        let entry = GameEntry(
            title: meta.cleanTitle,
            system: meta.system,
            romRelativePath: relativePath,
            originalFileName: fileName,
            sha256: meta.sha256,
            fileSizeBytes: Int64(data.count),
            internalHeaderTitle: meta.internalHeaderTitle,
            hasBatteryRAM: meta.hasBatteryRAM,
            mapperInfo: meta.mapperInfo
        )
        try await store.upsert(entry)
        return (entry, false)
    }

    private func importDirectory(_ dirURL: URL, into summary: inout ImportSummary) async {
        guard let enumerator = FileManager.default.enumerator(
            at: dirURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var candidateFiles: [URL] = []
        for case let fileURL as URL in enumerator {
            let ext = fileURL.pathExtension.lowercased()
            if ConsoleSystem.allSupportedExtensions.contains(ext) {
                candidateFiles.append(fileURL)
            }
        }

        for fileURL in candidateFiles {
            await importSingleFile(fileURL, into: &summary)
        }
    }

    private func importSingleFile(_ url: URL, into summary: inout ImportSummary) async {
        let ext = url.pathExtension.lowercased()
        do {
            let data = try Data(contentsOf: url)
            if ext == "zip" {
                let entries = try ZipExtractor.extractEntries(from: data)
                var foundValidROM = false
                for entry in entries {
                    let innerExt = (entry.fileName as NSString).pathExtension.lowercased()
                    guard ConsoleSystem.detect(fileExtension: innerExt, headerData: entry.data) != nil else {
                        continue
                    }
                    foundValidROM = true
                    do {
                        let res = try await importData(entry.data, fileName: entry.fileName)
                        if res.isDuplicate {
                            summary.duplicates.append(res.entry)
                        } else {
                            summary.imported.append(res.entry)
                        }
                    } catch {
                        summary.failed.append((fileName: entry.fileName, reason: error.localizedDescription))
                    }
                }
                if !foundValidROM {
                    summary.failed.append((fileName: url.lastPathComponent, reason: "No supported ROM found inside ZIP archive."))
                }
            } else {
                let res = try await importData(data, fileName: url.lastPathComponent)
                if res.isDuplicate {
                    summary.duplicates.append(res.entry)
                } else {
                    summary.imported.append(res.entry)
                }
            }
        } catch {
            summary.failed.append((fileName: url.lastPathComponent, reason: error.localizedDescription))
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
