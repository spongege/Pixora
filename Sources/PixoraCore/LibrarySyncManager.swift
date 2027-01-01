import Foundation

/// Summary of a cross-device folder / iCloud Drive synchronization pass.
public struct SyncReport: Sendable, Equatable {
    public var uploadedFiles: Int = 0
    public var downloadedFiles: Int = 0
    public var skippedUnchanged: Int = 0
    public var errors: [String] = []
    public var completedAt: Date = Date()

    public init() {}

    public var summaryText: String {
        if !errors.isEmpty {
            return "Synced with \(errors.count) warning(s) • ↑\(uploadedFiles) ↓\(downloadedFiles)"
        }
        if uploadedFiles == 0 && downloadedFiles == 0 {
            return "Everything is already up to date"
        }
        return "Synced ↑\(uploadedFiles) uploaded • ↓\(downloadedFiles) downloaded"
    }
}

/// Cross-device bidirectional sync & full backup engine compatible with iCloud Drive, SMB, and shared folders
/// without requiring paid CloudKit developer entitlements (works identically on sideloaded iPhone & macOS!).
public actor LibrarySyncManager {
    private let paths: PixoraPaths

    private let saveManager: SaveManager

    public init(paths: PixoraPaths, saveManager: SaveManager? = nil) {
        self.paths = paths
        self.saveManager = saveManager ?? SaveManager(paths: paths)
    }

    /// Creates a persistent security-scoped bookmark for a user-selected iCloud Drive / shared folder.
    public static func makeBookmark(for folderURL: URL) throws -> Data {
        let scoped = folderURL.startAccessingSecurityScopedResource()
        defer { if scoped { folderURL.stopAccessingSecurityScopedResource() } }
        #if os(macOS)
        return try folderURL.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        #else
        return try folderURL.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        #endif
    }

    /// Resolves a stored folder bookmark back into a usable URL.
    public static func resolveBookmark(_ data: Data) -> URL? {
        var stale = false
        #if os(macOS)
        return try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale)
        #else
        return try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        #endif
    }

    /// Bidirectionally syncs Battery Saves, Save States, Cheats, Artwork, and optionally ROMs
    /// using newest-modification-date conflict resolution with automatic `.bak` protection on `.sav` overwrites.
    public func sync(with remoteRoot: URL, includeROMs: Bool = false, games: [GameEntry]? = nil) async throws -> SyncReport {
        let scoped = remoteRoot.startAccessingSecurityScopedResource()
        defer { if scoped { remoteRoot.stopAccessingSecurityScopedResource() } }

        try paths.ensureDirectoriesExist()
        let fm = FileManager.default
        if !fm.fileExists(atPath: remoteRoot.path) {
            try fm.createDirectory(at: remoteRoot, withIntermediateDirectories: true)
        }

        let library: [GameEntry]
        if let games { library = games }
        else { library = try await LibraryStore(paths: paths).load() }
        let local = paths
        let remote = PixoraPaths(rootURL: remoteRoot)
        var report = try await saveManager.syncSaveFiles(with: remote, games: library) { report in
            Self.syncDirectoryTree(localDir: local.batterySavesDirectory, remoteDir: remote.batterySavesDirectory,
                                   report: &report, saveFiles: true)
            Self.syncDirectoryTree(localDir: local.saveStatesDirectory, remoteDir: remote.saveStatesDirectory,
                                   report: &report, saveFiles: true)
        }
        var subpaths = [
            "Library/Cheats",
            "Artwork",
            "Skins"
        ]
        if includeROMs {
            subpaths.append("ROMs")
        }

        for rel in subpaths {
            let localDir = paths.rootURL.appendingPathComponent(rel, isDirectory: true)
            let remoteDir = remoteRoot.appendingPathComponent(rel, isDirectory: true)
            Self.syncDirectoryTree(localDir: localDir, remoteDir: remoteDir, report: &report)
        }
        return report
    }

    /// Creates a timestamped full saves + cheats + library snapshot folder under `Backups/`.
    public func createLocalBackupSnapshot() throws -> URL {
        try paths.ensureDirectoriesExist()
        let fm = FileManager.default
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let folderName = "PixoraBackup_\(formatter.string(from: Date()))"
        let dest = paths.backupsDirectory.appendingPathComponent(folderName, isDirectory: true)
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)

        for rel in ["Saves", "Library", "Skins"] {
            let src = paths.rootURL.appendingPathComponent(rel, isDirectory: true)
            let dst = dest.appendingPathComponent(rel, isDirectory: true)
            if fm.fileExists(atPath: src.path) {
                try fm.copyItem(at: src, to: dst)
            }
        }
        return dest
    }

    private static func syncDirectoryTree(localDir: URL, remoteDir: URL, report: inout SyncReport, saveFiles: Bool = false) {
        let fm = FileManager.default
        try? fm.createDirectory(at: localDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: remoteDir, withIntermediateDirectories: true)

        let localFiles = collectRelativeFiles(under: localDir)
        let remoteFiles = collectRelativeFiles(under: remoteDir)
        let allKeys = Set(localFiles.keys).union(remoteFiles.keys)

        // Publish indexes only after the referenced state and thumbnail files have arrived.
        let ordered = allKeys.sorted { lhs, rhs in
            if lhs.hasSuffix("/states.json") != rhs.hasSuffix("/states.json") { return rhs.hasSuffix("/states.json") }
            return lhs < rhs
        }
        for relPath in ordered {
            if relPath.hasSuffix("/states.json") && !report.errors.isEmpty { continue }
            // Skip transient backup files
            if relPath.hasSuffix(".bak") { continue }

            let lMeta = localFiles[relPath]
            let rMeta = remoteFiles[relPath]
            let lURL = localDir.appendingPathComponent(relPath)
            let rURL = remoteDir.appendingPathComponent(relPath)

            switch (lMeta, rMeta) {
            case let (l?, nil):
                if copyFileAtomically(from: lURL, to: rURL, modDate: l.modDate, backupDest: false) {
                    report.uploadedFiles += 1
                } else {
                    report.errors.append("Failed to upload \(relPath)")
                }

            case let (nil, r?):
                if copyFileAtomically(from: rURL, to: lURL, modDate: r.modDate, backupDest: false) {
                    report.downloadedFiles += 1
                } else {
                    report.errors.append("Failed to download \(relPath)")
                }

            case let (l?, r?):
                let diff = l.modDate.timeIntervalSince(r.modDate)
                if saveFiles && (relPath.hasSuffix(".sav") || relPath.hasSuffix("/states.json")) {
                    do {
                        let lhs = try Data(contentsOf: lURL, options: .mappedIfSafe)
                        let rhs = try Data(contentsOf: rURL, options: .mappedIfSafe)
                        if lhs == rhs { report.skippedUnchanged += 1; continue }
                        let upload = diff == 0 ? lhs.lexicographicallyPrecedes(rhs) : diff > 0
                        let ok = copyFileAtomically(from: upload ? lURL : rURL, to: upload ? rURL : lURL,
                                                    modDate: upload ? l.modDate : r.modDate, backupDest: relPath.hasSuffix(".sav"))
                        if !ok { report.errors.append("Failed to sync \(relPath)") }
                        else if upload { report.uploadedFiles += 1 } else { report.downloadedFiles += 1 }
                    } catch { report.errors.append("\(relPath): \(error.localizedDescription)") }
                } else if abs(diff) <= 1.5 && l.size == r.size {
                    report.skippedUnchanged += 1
                } else if diff > 1.5 {
                    if copyFileAtomically(from: lURL, to: rURL, modDate: l.modDate, backupDest: relPath.hasSuffix(".sav")) {
                        report.uploadedFiles += 1
                    } else {
                        report.errors.append("Failed to upload \(relPath)")
                    }
                } else if diff < -1.5 {
                    if copyFileAtomically(from: rURL, to: lURL, modDate: r.modDate, backupDest: relPath.hasSuffix(".sav")) {
                        report.downloadedFiles += 1
                    } else {
                        report.errors.append("Failed to download \(relPath)")
                    }
                } else {
                    report.skippedUnchanged += 1
                }

            case (nil, nil):
                break
            }
        }
    }

    private struct FileMeta {
        let size: Int64
        let modDate: Date
    }

    private static func collectRelativeFiles(under root: URL) -> [String: FileMeta] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return [:]
        }

        let rootPath = root.standardizedFileURL.path
        var map: [String: FileMeta] = [:]

        for case let url as URL in enumerator {
            guard let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
                  vals.isRegularFile == true else { continue }
            let full = url.standardizedFileURL.path
            guard full.hasPrefix(rootPath) else { continue }
            var rel = String(full.dropFirst(rootPath.count))
            if rel.hasPrefix("/") { rel.removeFirst() }
            if rel.isEmpty { continue }
            map[rel] = FileMeta(
                size: Int64(vals.fileSize ?? 0),
                modDate: vals.contentModificationDate ?? .distantPast
            )
        }
        return map
    }

    private static func copyFileAtomically(from src: URL, to dst: URL, modDate: Date, backupDest: Bool) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            if backupDest && fm.fileExists(atPath: dst.path) {
                let bak = dst.appendingPathExtension("bak")
                try? fm.removeItem(at: bak)
                try? fm.copyItem(at: dst, to: bak)
            }
            let data = try Data(contentsOf: src)
            try data.write(to: dst, options: .atomic)
            try? fm.setAttributes([.modificationDate: modDate], ofItemAtPath: dst.path)
            return true
        } catch {
            return false
        }
    }
}
