import Foundation

/// Thread-safe, atomic local game library store backed by JSON persistence.
public actor LibraryStore {
    private let paths: PixoraPaths
    private var games: [UUID: GameEntry] = [:]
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
            return []
        }
        let data = try Data(contentsOf: url)
        let list = try decoder.decode([GameEntry].self, from: data)
        games = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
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

    public func upsert(_ entry: GameEntry) throws {
        games[entry.id] = entry
        try persist()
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

    public func delete(id: UUID, deleteFiles: Bool = true) throws {
        guard let entry = games.removeValue(forKey: id) else { return }
        if deleteFiles {
            let fm = FileManager.default
            let romURL = paths.romURL(for: entry)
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
