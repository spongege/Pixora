import Foundation

extension SaveManager {
    @discardableResult
    func archiveBatteryFile(_ url: URL, game: GameEntry, source: String = SaveHistory.thisDevice) throws -> String? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !data.isEmpty else { return nil }
        let date = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
        return try SaveHistory(paths: paths).capture(data, game: game, kind: .battery, date: date, label: "In-game save", source: source)
    }

    func archiveState(_ record: SaveStateRecord, game: GameEntry, source: PixoraPaths) throws {
        let dir = source.saveStateDirectory(for: record.gameID)
        let url = dir.appendingPathComponent(record.fileName)
        let header = try envelopeHeader(at: url)
        guard header.systemID == game.system.rawValue, header.romSHA256 == game.sha256,
              header.coreID == record.coreID else { throw HistoryError.invalidVersion }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let preview = try record.thumbnailFileName.flatMap { name -> Data? in
            let url = dir.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return try Data(contentsOf: url)
        }
        try SaveHistory(paths: paths).capture(data, game: game, kind: .state, date: record.updatedAt,
                                              label: record.label, coreID: header.coreID, thumbnail: preview,
                                              slotKey: record.id.uuidString, source: source.rootURL == paths.rootURL ? SaveHistory.thisDevice : "Shared folder")
    }

    public func versions(for game: GameEntry) throws -> [SaveVersion] {
        let history = SaveHistory(paths: paths)
        // A pre-history installation may still have its last cartridge backup.
        try archiveBatteryFile(paths.batterySaveURL(for: game).appendingPathExtension("bak"), game: game)
        try history.prune(game)
        return try history.list(game)
    }

    public func batteryData(from version: SaveVersion, for game: GameEntry) throws -> Data {
        guard version.kind == .battery else { throw HistoryError.invalidVersion }
        return try SaveHistory(paths: paths).read(version, game: game).0
    }

    public func previewURL(for version: SaveVersion, game: GameEntry) throws -> URL? {
        guard version.thumbnailDigest != nil else { return nil }
        return try SaveHistory(paths: paths).location(version, game: game).appendingPathComponent("preview.png")
    }

    /// Restoring an instant snapshot creates a separate manual slot, including its original preview.
    /// A battery restore uses the normal SRAM writer so the displaced progress can itself be restored.
    @discardableResult
    public func restore(_ version: SaveVersion, for game: GameEntry) throws -> SaveStateRecord? {
        let (payload, image) = try SaveHistory(paths: paths).read(version, game: game)
        switch version.kind {
        case .battery:
            try saveBatterySave(payload, for: game)
            return nil
        case .state:
            let (meta, raw) = try unpackEnvelope(payload)
            guard meta.romSHA256 == game.sha256, meta.systemID == game.system.rawValue,
                  meta.coreID == version.coreID else { throw HistoryError.invalidVersion }
            return try saveState(game: game, slot: nextAvailableManualSlot(for: game.id),
                                 label: "Restored · \(version.label)", coreID: meta.coreID,
                                 rawState: raw, thumbnailPNG: image)
        }
    }

    /// All live save replacements and their preimages use the same actor as gameplay writes.
    func syncSaveFiles(with remote: PixoraPaths, games: [GameEntry],
                       copyLive: @Sendable (inout SyncReport) -> Void) throws -> SyncReport {
        var report = SyncReport()
        let history = SaveHistory(paths: paths)
        let other = SaveHistory(paths: remote)
        let byROM = Dictionary(games.map { ($0.sha256, $0) }, uniquingKeysWith: { first, _ in first })
        for source in [paths, remote] {
            let origin = source.rootURL == paths.rootURL ? SaveHistory.thisDevice : "Shared folder"
            for game in games {
                let file = source.batterySaveURL(for: game)
                try archiveBatteryFile(file.appendingPathExtension("bak"), game: game, source: origin)
                try archiveBatteryFile(file, game: game, source: origin)
            }
            // Legacy state indexes use installation-specific game UUIDs. Read the ROM identity
            // from the state itself so independently imported games share one history.
            let fm = FileManager.default
            guard fm.fileExists(atPath: source.saveStatesDirectory.path) else { continue }
            let dirs = try fm.contentsOfDirectory(at: source.saveStatesDirectory, includingPropertiesForKeys: nil,
                                                  options: [.skipsHiddenFiles])
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            for dir in dirs {
                let index = dir.appendingPathComponent("states.json")
                guard let id = UUID(uuidString: dir.lastPathComponent), fm.fileExists(atPath: index.path) else { continue }
                let records = try decoder.decode([SaveStateRecord].self, from: Data(contentsOf: index))
                for record in records {
                    guard record.gameID == id, record.fileName == (record.fileName as NSString).lastPathComponent,
                          record.thumbnailFileName.map({ $0 == ($0 as NSString).lastPathComponent }) ?? true
                    else { throw HistoryError.invalidVersion }
                    let header = try envelopeHeader(at: dir.appendingPathComponent(record.fileName))
                    if let game = byROM[header.romSHA256] { try archiveState(record, game: game, source: source) }
                }
            }
        }
        for game in games { try history.merge(with: other, game: game, report: &report) }
        copyLive(&report)
        return report
    }
}
