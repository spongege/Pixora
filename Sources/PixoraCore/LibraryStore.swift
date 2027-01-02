import Foundation

/// Thread-safe, atomic local game library store backed by JSON persistence.
public actor LibraryStore {
    private let paths: PixoraPaths
    private var games: [UUID: GameEntry] = [:]
    private var loaded = false
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(paths: PixoraPaths) {
        self.paths = paths
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    public func load() throws -> [GameEntry] {
        try paths.ensureDirectoriesExist()
        let url = paths.libraryIndexURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            games = [:]
            loaded = true
            return []
        }
        let data = try Data(contentsOf: url)
        let list = try decoder.decode([GameEntry].self, from: data)
        games = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
        loaded = true
        return sortedGames(by: .recentlyPlayed)
    }

    public func allGames(sortedBy order: LibrarySortOrder = .recentlyPlayed) -> [GameEntry] {
        sortedGames(by: order)
    }

    public func game(id: UUID) -> GameEntry? {
        games[id]
    }

    public func game(sha256: String) -> GameEntry? {
        games.values.first { $0.sha256 == sha256 }
    }

    /// Import and index a ROM as one actor operation, including simultaneous Inbox and Files imports.
    func insertROM(_ entry: GameEntry, data: Data) throws -> (entry: GameEntry, isDuplicate: Bool) {
        if !loaded { _ = try load() }
        if let existing = game(sha256: entry.sha256) {
            let url = paths.romURL(for: existing)
            if !FileManager.default.isReadableFile(atPath: url.path) || (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) != data.count {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
            }
            if existing.catalogFingerprint == nil, let fingerprint = entry.catalogFingerprint {
                var upgraded = existing
                upgraded.catalogFingerprint = fingerprint
                games[existing.id] = upgraded
                do { try persist() } catch { games[existing.id] = existing; throw error }
                return (upgraded, true)
            }
            return (existing, true)
        }
        let url = paths.romURL(for: entry)
        try data.write(to: url, options: .atomic)
        games[entry.id] = entry
        do {
            try persist()
        } catch {
            games.removeValue(forKey: entry.id)
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        return (entry, false)
    }

    public func upsert(_ entry: GameEntry) throws {
        let old = games.updateValue(entry, forKey: entry.id)
        do { try persist() } catch { games[entry.id] = old; throw error }
    }

    func insertDiscSet(_ disc: DiscSet) throws -> (entry: GameEntry, isDuplicate: Bool) {
        if !loaded { _ = try load() }
        let existing = game(sha256: disc.digest)
        try paths.ensureDirectoriesExist()
        let fm = FileManager.default
        let base = paths.romsDirectory.appendingPathComponent(ConsoleSystem.ps1.rawValue)
        let entry = GameEntry(
            title: ROMHeaderParser.sanitizeDisplayTitle(from: disc.entryName), system: .ps1,
            romRelativePath: "ps1/\(disc.digest)/\(disc.entryName)", originalFileName: disc.entryName,
            sha256: disc.digest, fileSizeBytes: disc.files.values.reduce(Int64(0)) { $0 + Int64($1.count) },
            hasBatteryRAM: true, mapperInfo: "PlayStation Disc"
        )
        let destination = base.appendingPathComponent(disc.digest, isDirectory: true)
        if fm.fileExists(atPath: destination.path) {
            for (name, bytes) in disc.files {
                let file = destination.appendingPathComponent(name)
                guard file.resolvingSymlinksInPath().standardizedFileURL.path ==
                      base.resolvingSymlinksInPath().appendingPathComponent(disc.digest).appendingPathComponent(name).standardizedFileURL.path
                else { throw DiscSet.ReadError.invalid(name) }
                if (try? Data(contentsOf: file, options: .mappedIfSafe)) != bytes {
                    try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try bytes.write(to: file, options: .atomic)
                }
            }
            if let existing { return (existing, true) }
            try upsert(entry)
            return (entry, false)
        }
        let staging = base.appendingPathComponent(".\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        for (name, data) in disc.files {
            let file = staging.appendingPathComponent(name)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
        }
        try fm.moveItem(at: staging, to: destination)
        if let existing { return (existing, true) }
        do {
            try upsert(entry)
        } catch {
            games.removeValue(forKey: entry.id)
            try? fm.removeItem(at: destination)
            throw error
        }
        return (entry, false)
    }

    private func contentURL(for game: GameEntry) -> URL {
        let url = paths.romURL(for: game)
        let components = game.romRelativePath.split(separator: "/")
        if components.count == 3, components[0] == "ps1", String(components[1]) == game.sha256,
           GameLaunchLink.url(for: game) != nil {
            return url.deletingLastPathComponent()
        }
        return url
    }

    public func toggleFavorite(id: UUID) throws -> GameEntry? {
        guard var entry = games[id] else { return nil }
        entry.isFavorite.toggle()
        games[id] = entry
        try persist()
        return entry
    }

    public func updateTitle(id: UUID, title: String) throws -> GameEntry? {
        guard var entry = games[id] else { return nil }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return entry }
        entry.title = trimmed
        games[id] = entry
        try persist()
        return entry
    }

    public func updateArtwork(id: UUID, imageData: Data, fileExtension: String = "png") throws -> GameEntry? {
        guard var entry = games[id] else { return nil }
        try paths.ensureDirectoriesExist()
        let fileName = "\(entry.id.uuidString).\(fileExtension.lowercased())"
        let dest = paths.artworkDirectory.appendingPathComponent(fileName)
        try imageData.write(to: dest, options: .atomic)
        entry.artworkFileName = fileName
        games[id] = entry
        try persist()
        return entry
    }

    public func recordPlaySession(id: UUID, durationSeconds: Double) throws -> GameEntry? {
        guard var entry = games[id] else { return nil }
        entry.lastPlayedAt = Date()
        entry.playTimeSeconds += max(0, durationSeconds)
        games[id] = entry
        try persist()
        return entry
    }

    public func updateOverrides(id: UUID, overrides: GameOverrides?) throws -> GameEntry? {
        guard var entry = games[id] else { return nil }
        let cleaned = (overrides?.isEmpty == true) ? nil : overrides
        entry.overrides = cleaned
        entry.preferredCoreID = cleaned?.preferredCoreID
        games[id] = entry
        try persist()
        return entry
    }

    public func setCollections(id: UUID, collections: [String]) throws -> GameEntry? {
        guard var entry = games[id] else { return nil }
        let normalized = Array(Set(
            collections
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )).sorted()
        entry.collections = normalized.isEmpty ? nil : normalized
        games[id] = entry
        try persist()
        return entry
    }

    public func allCollectionNames() -> [String] {
        var names = Set<String>()
        for g in games.values {
            if let cols = g.collections { names.formUnion(cols) }
        }
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public func batchSetFavorite(ids: Set<UUID>, isFavorite: Bool) throws {
        var changed = false
        for id in ids {
            if var entry = games[id] {
                entry.isFavorite = isFavorite
                games[id] = entry
                changed = true
            }
        }
        if changed { try persist() }
    }

    public func batchDelete(ids: Set<UUID>, deleteFiles: Bool = true) throws {
        for id in ids {
            guard let entry = games.removeValue(forKey: id) else { continue }
            if deleteFiles {
                let fm = FileManager.default
                try? fm.removeItem(at: contentURL(for: entry))
                if let artURL = paths.artworkURL(for: entry) { try? fm.removeItem(at: artURL) }
                try? fm.removeItem(at: paths.saveStateDirectory(for: entry.id))
            }
        }
        try persist()
    }

    public func delete(id: UUID, deleteFiles: Bool = true) throws {
        guard let entry = games.removeValue(forKey: id) else { return }
        if deleteFiles {
            let fm = FileManager.default
            let romURL = contentURL(for: entry)
            try? fm.removeItem(at: romURL)
            if let artURL = paths.artworkURL(for: entry) {
                try? fm.removeItem(at: artURL)
            }
            let stateDir = paths.saveStateDirectory(for: entry.id)
            try? fm.removeItem(at: stateDir)
        }
        try persist()
    }

    private func sortedGames(by order: LibrarySortOrder) -> [GameEntry] {
        let values = Array(games.values)
        switch order {
        case .recentlyPlayed:
            return values.sorted { lhs, rhs in
                switch (lhs.lastPlayedAt, rhs.lastPlayedAt) {
                case let (l?, r?): return l > r
                case (_?, nil):    return true
                case (nil, _?):    return false
                case (nil, nil):   return lhs.dateAdded > rhs.dateAdded
                }
            }
        case .titleAscending:
            return values.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .dateAdded:
            return values.sorted { $0.dateAdded > $1.dateAdded }
        case .system:
            return values.sorted {
                if $0.system == $1.system {
                    return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                }
                return $0.system.shortName < $1.system.shortName
            }
        }
    }

    private func persist() throws {
        try paths.ensureDirectoriesExist()
        let ordered = Array(games.values).sorted { $0.dateAdded < $1.dateAdded }
        let data = try encoder.encode(ordered)
        try data.write(to: paths.libraryIndexURL, options: .atomic)
    }
}
