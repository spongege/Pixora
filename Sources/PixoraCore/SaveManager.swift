import Foundation
import Compression

public enum SaveManagerError: Error, LocalizedError, Sendable {
    case invalidStateEnvelope
    case incompatibleCore(expected: String, actual: String)
    case incompatibleROM
    case compressionFailed
    case decompressionFailed
    case stateFileMissing
    case stateIsLocked

    public var errorDescription: String? {
        switch self {
        case .invalidStateEnvelope:
            return "Save state file is corrupted or uses an unsupported format."
        case .incompatibleCore(let expected, let actual):
            return "Save state was created by core '\(expected)', incompatible with '\(actual)'."
        case .incompatibleROM:
            return "Save state belongs to a different game ROM."
        case .compressionFailed:
            return "Failed to compress save state payload."
        case .decompressionFailed:
            return "Failed to decompress save state payload."
        case .stateFileMissing:
            return "Save state file could not be found on disk."
        case .stateIsLocked:
            return "This save state is locked. Unlock it before overwriting or deleting."
        }
    }
}

struct SaveStateEnvelopeMeta: Codable {
    let systemID: String
    let coreID: String
    let romSHA256: String
    let uncompressedSize: Int
    let savedAt: Date
}

/// Manages both in-game Battery RAM (.sav) and compressed Instant Save States (.pxstate) with thumbnails.
public actor SaveManager {
    private static let envelopeMagic: [UInt8] = [0x50, 0x58, 0x53, 0x54] // "PXST"
    private static let envelopeVersion: UInt32 = 1
    private static let flagCompressed: UInt32 = 1 << 0

    let paths: PixoraPaths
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

    // MARK: - In-Game Battery Save (SRAM)

    public func batterySaveInfo(for game: GameEntry) -> BatterySaveInfo {
        let url = paths.batterySaveURL(for: game)
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path),
              let attrs = try? fm.attributesOfItem(atPath: url.path) else {
            return BatterySaveInfo(gameID: game.id, fileURL: url, exists: false, sizeBytes: 0, modifiedAt: nil)
        }
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let mod = attrs[.modificationDate] as? Date
        return BatterySaveInfo(gameID: game.id, fileURL: url, exists: true, sizeBytes: size, modifiedAt: mod)
    }

    public func loadBatterySave(for game: GameEntry) -> Data? {
        let url = paths.batterySaveURL(for: game)
        return try? Data(contentsOf: url)
    }

    /// Atomically persists SRAM and rotates a single `.bak` backup to prevent save loss on crashes.
    public func saveBatterySave(_ data: Data, for game: GameEntry) throws {
        guard !data.isEmpty else { return }
        try paths.ensureDirectoriesExist()
        let url = paths.batterySaveURL(for: game)
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            let previous = try Data(contentsOf: url)
            guard previous != data else { return }
            try archiveBatteryFile(url.appendingPathExtension("bak"), game: game)
            let displaced = try archiveBatteryFile(url, game: game)
            try SaveHistory(paths: paths).prune(game, protecting: displaced)
            let backup = url.appendingPathExtension("bak")
            let date = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            try previous.write(to: backup, options: .atomic)
            if let date { try fm.setAttributes([.modificationDate: date], ofItemAtPath: backup.path) }
        }
        try data.write(to: url, options: .atomic)
    }

    public func importBatterySave(from sourceURL: URL, for game: GameEntry) throws {
        let scoped = sourceURL.startAccessingSecurityScopedResource()
        defer { if scoped { sourceURL.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: sourceURL)
        try saveBatterySave(data, for: game)
    }

    public func deleteBatterySave(for game: GameEntry) throws {
        let url = paths.batterySaveURL(for: game)
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            try archiveBatteryFile(url.appendingPathExtension("bak"), game: game)
            let displaced = try archiveBatteryFile(url, game: game)
            try SaveHistory(paths: paths).prune(game, protecting: displaced)
            try fm.removeItem(at: url)
        }
    }

    // MARK: - Instant Save States (.pxstate)

    public func listSaveStates(for gameID: UUID) -> [SaveStateRecord] {
        (try? readStateIndex(for: gameID)) ?? []
    }

    private func readStateIndex(for gameID: UUID) throws -> [SaveStateRecord] {
        let indexURL = stateIndexURL(for: gameID)
        guard FileManager.default.fileExists(atPath: indexURL.path) else { return [] }
        let records = try decoder.decode([SaveStateRecord].self, from: Data(contentsOf: indexURL))
        // Legacy indexes store whole-second dates. Preserve insertion order on ties.
        return records.enumerated().sorted { lhs, rhs in
            if lhs.element.updatedAt == rhs.element.updatedAt { return lhs.offset < rhs.offset }
            return lhs.element.updatedAt > rhs.element.updatedAt
        }.map(\.element)
    }

    public func latestSaveState(for gameID: UUID) -> SaveStateRecord? {
        listSaveStates(for: gameID).first
    }

    public func recentCheckpoints(for games: [GameEntry], limit: Int) -> [(game: GameEntry, state: SaveStateRecord)] {
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: paths.saveStatesDirectory.path)) ?? []
        let gamesByID = Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let checkpoints = folders.compactMap { folder -> (game: GameEntry, state: SaveStateRecord)? in
            guard let id = UUID(uuidString: folder), let game = gamesByID[id],
                  let newest = listSaveStates(for: game.id).first(where: {
                FileManager.default.fileExists(atPath: stateFileURL(for: $0).path)
            }) else { return nil }
            return (game, newest)
        }
        return Array(checkpoints.sorted {
            if $0.state.updatedAt == $1.state.updatedAt { return $0.game.id.uuidString < $1.game.id.uuidString }
            return $0.state.updatedAt > $1.state.updatedAt
        }.prefix(max(0, limit)))
    }

    public func thumbnailURL(for record: SaveStateRecord) -> URL? {
        guard let name = record.thumbnailFileName else { return nil }
        return paths.saveStateDirectory(for: record.gameID).appendingPathComponent(name)
    }

    public func stateFileURL(for record: SaveStateRecord) -> URL {
        paths.saveStateDirectory(for: record.gameID).appendingPathComponent(record.fileName)
    }

    @discardableResult
    public func saveState(
        game: GameEntry,
        slot: Int,
        label: String? = nil,
        coreID: String,
        rawState: Data,
        thumbnailPNG: Data? = nil
    ) throws -> SaveStateRecord {
        try paths.ensureDirectoriesExist()
        let dir = paths.saveStateDirectory(for: game.id)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }

        var records = try readStateIndex(for: game.id)
        let now = Date()

        var retired: [SaveStateRecord] = []
        let existing: SaveStateRecord?
        if slot == SaveStateRecord.autoSaveSlot {
            // Publish the new generation before reclaiming the older files. A locked
            // checkpoint becomes a manual save and remains independently loadable.
            existing = nil
            var nextManualSlot = (records.map(\.slot).max() ?? 0) + 1
            nextManualSlot = max(1, nextManualSlot)
            for index in records.indices where records[index].isAutoSave {
                if records[index].isLocked {
                    records[index].slot = nextManualSlot
                    nextManualSlot += 1
                } else if records[index].slot == SaveStateRecord.autoSaveSlot {
                    records[index].slot = SaveStateRecord.previousAutoSaveSlot
                    records[index].label = "Previous Auto Save"
                } else {
                    retired.append(records[index])
                }
            }
            let retiredIDs = Set(retired.map(\.id))
            records.removeAll { retiredIDs.contains($0.id) }
        } else {
            existing = records.first { $0.slot == slot }
            if let existing {
                guard !existing.isLocked else { throw SaveManagerError.stateIsLocked }
                retired.append(existing)
                records.removeAll { $0.id == existing.id }
            }
        }
        let recordID = existing?.id ?? UUID()
        let createdAt = existing?.createdAt ?? now
        let resolvedLabel = label ?? existing?.label ?? defaultLabel(for: slot)
        let generation = UUID().uuidString
        let stateFileName = "\(generation).pxstate"
        let envelopeData = try packEnvelope(
            rawState: rawState,
            systemID: game.system.rawValue,
            coreID: coreID,
            romSHA256: game.sha256,
            savedAt: now
        )
        let stateURL = dir.appendingPathComponent(stateFileName)
        try envelopeData.write(to: stateURL, options: .atomic)

        let thumbName = thumbnailPNG.flatMap { $0.isEmpty ? nil : "\(generation).png" }
        var published = false
        defer {
            if !published {
                try? FileManager.default.removeItem(at: stateURL)
                if let thumbName { try? FileManager.default.removeItem(at: dir.appendingPathComponent(thumbName)) }
            }
        }
        if let thumbName, let thumbnailPNG {
            try thumbnailPNG.write(to: dir.appendingPathComponent(thumbName), options: .atomic)
        }

        let record = SaveStateRecord(
            id: recordID,
            gameID: game.id,
            slot: slot,
            label: resolvedLabel,
            fileName: stateFileName,
            thumbnailFileName: thumbName,
            coreID: coreID,
            createdAt: createdAt,
            updatedAt: now,
            sizeBytes: Int64(envelopeData.count)
        )

        for old in retired {
            try archiveState(old, game: game, source: paths)
        }
        if !retired.isEmpty { try SaveHistory(paths: paths).prune(game) }
        records.insert(record, at: 0)
        try persistStateIndex(records, for: game.id)
        published = true
        for old in retired {
            try? FileManager.default.removeItem(at: stateFileURL(for: old))
            if let thumb = thumbnailURL(for: old) { try? FileManager.default.removeItem(at: thumb) }
        }
        return record
    }

    public func loadState(
        record: SaveStateRecord,
        expectedGame: GameEntry,
        expectedCoreID: String
    ) throws -> Data {
        let url = stateFileURL(for: record)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw SaveManagerError.stateFileMissing
        }
        let envelopeData = try Data(contentsOf: url)
        let (meta, rawPayload) = try unpackEnvelope(envelopeData)
        guard meta.romSHA256 == expectedGame.sha256 else {
            throw SaveManagerError.incompatibleROM
        }
        guard meta.coreID == expectedCoreID else {
            throw SaveManagerError.incompatibleCore(expected: meta.coreID, actual: expectedCoreID)
        }
        return rawPayload
    }

    public func renameState(record: SaveStateRecord, newLabel: String) throws -> SaveStateRecord {
        let trimmed = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        var records = try readStateIndex(for: record.gameID)
        guard let idx = records.firstIndex(where: { $0.id == record.id }) else { return record }
        if !trimmed.isEmpty {
            records[idx].label = trimmed
        }
        try persistStateIndex(records, for: record.gameID)
        return records[idx]
    }

    public func toggleLock(record: SaveStateRecord) throws -> SaveStateRecord {
        var records = try readStateIndex(for: record.gameID)
        guard let idx = records.firstIndex(where: { $0.id == record.id }) else { return record }
        records[idx].isLocked.toggle()
        try persistStateIndex(records, for: record.gameID)
        return records[idx]
    }

    func envelopeHeader(at url: URL) throws -> SaveStateEnvelopeMeta {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let prefix = [UInt8](try file.read(upToCount: 16) ?? Data())
        guard prefix.count == 16, Array(prefix.prefix(4)) == Self.envelopeMagic,
              readUInt32LE(prefix, 4) == Self.envelopeVersion else { throw SaveManagerError.invalidStateEnvelope }
        let length = Int(readUInt32LE(prefix, 12))
        guard (1...65536).contains(length), let bytes = try file.read(upToCount: length), bytes.count == length
        else { throw SaveManagerError.invalidStateEnvelope }
        return try decoder.decode(SaveStateEnvelopeMeta.self, from: bytes)
    }

    public func deleteState(_ record: SaveStateRecord, for game: GameEntry? = nil) throws {
        var records = try readStateIndex(for: record.gameID)
        guard let current = records.first(where: { $0.id == record.id }) else { return }
        guard !current.isLocked else { throw SaveManagerError.stateIsLocked }
        let source = stateFileURL(for: current)
        let meta = try envelopeHeader(at: source)
        guard let system = ConsoleSystem(rawValue: meta.systemID) else { throw HistoryError.invalidVersion }
        let owner = game ?? GameEntry(id: record.gameID, title: "", system: system, romRelativePath: "",
                                       originalFileName: "", sha256: meta.romSHA256, fileSizeBytes: 0)
        try archiveState(current, game: owner, source: paths)
        try SaveHistory(paths: paths).prune(owner)
        records.removeAll { $0.id == current.id }
        try persistStateIndex(records, for: current.gameID)
        try? FileManager.default.removeItem(at: source)
        if let thumb = thumbnailURL(for: current) { try? FileManager.default.removeItem(at: thumb) }
    }

    /// Returns the next unused manual slot number (starting at 1).
    public func nextAvailableManualSlot(for gameID: UUID) -> Int {
        let used = Set(listSaveStates(for: gameID).map(\.slot))
        var slot = 1
        while used.contains(slot) { slot += 1 }
        return slot
    }

    /// Exports the raw `.pxstate` envelope bytes for backup or Mac <-> iPhone sharing.
    public func exportStateEnvelope(_ record: SaveStateRecord) throws -> Data {
        let url = stateFileURL(for: record)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw SaveManagerError.stateFileMissing
        }
        return try Data(contentsOf: url)
    }

    /// Imports an external `.pxstate` envelope file, verifying ROM SHA-256 integrity before indexing.
    @discardableResult
    public func importStateEnvelope(from sourceURL: URL, for game: GameEntry) throws -> SaveStateRecord {
        let scoped = sourceURL.startAccessingSecurityScopedResource()
        defer { if scoped { sourceURL.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: sourceURL)
        let (meta, rawPayload) = try unpackEnvelope(data)
        guard meta.romSHA256 == game.sha256 else {
            throw SaveManagerError.incompatibleROM
        }
        let slot = nextAvailableManualSlot(for: game.id)
        let label = "Imported Slot \(slot)"
        return try saveState(
            game: game,
            slot: slot,
            label: label,
            coreID: meta.coreID,
            rawState: rawPayload,
            thumbnailPNG: nil
        )
    }

    // MARK: - Envelope Packing / Unpacking

    private func packEnvelope(
        rawState: Data,
        systemID: String,
        coreID: String,
        romSHA256: String,
        savedAt: Date
    ) throws -> Data {
        let meta = SaveStateEnvelopeMeta(
            systemID: systemID,
            coreID: coreID,
            romSHA256: romSHA256,
            uncompressedSize: rawState.count,
            savedAt: savedAt
        )
        let metaData = try encoder.encode(meta)

        let compressedPayload = compressZlib(rawState)
        let useCompression = compressedPayload != nil && (compressedPayload!.count < rawState.count)
        let payload = useCompression ? compressedPayload! : rawState
        let flags: UInt32 = useCompression ? Self.flagCompressed : 0

        var out = Data(capacity: 16 + metaData.count + payload.count)
        out.append(contentsOf: Self.envelopeMagic)
        appendUInt32LE(&out, Self.envelopeVersion)
        appendUInt32LE(&out, flags)
        appendUInt32LE(&out, UInt32(metaData.count))
        out.append(metaData)
        out.append(payload)
        return out
    }

    func unpackEnvelope(_ data: Data) throws -> (SaveStateEnvelopeMeta, Data) {
        guard data.count >= 16 else { throw SaveManagerError.invalidStateEnvelope }
        let bytes = [UInt8](data)
        guard bytes[0] == Self.envelopeMagic[0],
              bytes[1] == Self.envelopeMagic[1],
              bytes[2] == Self.envelopeMagic[2],
              bytes[3] == Self.envelopeMagic[3] else {
            throw SaveManagerError.invalidStateEnvelope
        }

        let version = readUInt32LE(bytes, 4)
        guard version == Self.envelopeVersion else { throw SaveManagerError.invalidStateEnvelope }

        let flags = readUInt32LE(bytes, 8)
        let metaLen = Int(readUInt32LE(bytes, 12))
        guard 16 + metaLen <= bytes.count else { throw SaveManagerError.invalidStateEnvelope }

        let metaData = Data(bytes[16..<(16 + metaLen)])
        let meta = try decoder.decode(SaveStateEnvelopeMeta.self, from: metaData)
        let payloadSlice = Data(bytes[(16 + metaLen)...])

        guard meta.uncompressedSize > 0, meta.uncompressedSize <= 256 * 1024 * 1024 else {
            throw SaveManagerError.invalidStateEnvelope
        }
        if (flags & Self.flagCompressed) != 0 {
            guard let decompressed = decompressZlib(payloadSlice, expectedSize: meta.uncompressedSize) else {
                throw SaveManagerError.decompressionFailed
            }
            return (meta, decompressed)
        } else {
            guard payloadSlice.count == meta.uncompressedSize else { throw SaveManagerError.invalidStateEnvelope }
            return (meta, payloadSlice)
        }
    }

    private func compressZlib(_ input: Data) -> Data? {
        guard !input.isEmpty else { return Data() }
        let dstCapacity = max(input.count + 64, 1024)
        var dst = Data(count: dstCapacity)
        let written = dst.withUnsafeMutableBytes { dstBuf -> Int in
            input.withUnsafeBytes { srcBuf -> Int in
                guard let dstPtr = dstBuf.bindMemory(to: UInt8.self).baseAddress,
                      let srcPtr = srcBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_encode_buffer(dstPtr, dstCapacity, srcPtr, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0 else { return nil }
        dst.count = written
        return dst
    }

    private func decompressZlib(_ input: Data, expectedSize: Int) -> Data? {
        guard expectedSize > 0 else { return Data() }
        var dst = Data(count: expectedSize)
        let decoded = dst.withUnsafeMutableBytes { dstBuf -> Int in
            input.withUnsafeBytes { srcBuf -> Int in
                guard let dstPtr = dstBuf.bindMemory(to: UInt8.self).baseAddress,
                      let srcPtr = srcBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dstPtr, expectedSize, srcPtr, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard decoded == expectedSize else { return nil }
        return dst
    }

    private func stateIndexURL(for gameID: UUID) -> URL {
        paths.saveStateDirectory(for: gameID).appendingPathComponent("states.json")
    }

    private func persistStateIndex(_ records: [SaveStateRecord], for gameID: UUID) throws {
        let dir = paths.saveStateDirectory(for: gameID)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let data = try encoder.encode(records)
        try data.write(to: stateIndexURL(for: gameID), options: .atomic)
    }

    private func defaultLabel(for slot: Int) -> String {
        switch slot {
        case SaveStateRecord.autoSaveSlot:  return "Auto Save"
        case SaveStateRecord.quickSaveSlot: return "Quick Save"
        default:                            return "Slot \(slot)"
        }
    }

    private func appendUInt32LE(_ data: inout Data, _ value: UInt32) {
        var v = value.littleEndian
        withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
    }

    private func readUInt32LE(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) |
        (UInt32(b[o + 1]) << 8) |
        (UInt32(b[o + 2]) << 16) |
        (UInt32(b[o + 3]) << 24)
    }
}
