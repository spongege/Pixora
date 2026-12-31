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

private struct SaveStateEnvelopeMeta: Codable {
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

    private let paths: PixoraPaths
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
            let backupURL = url.appendingPathExtension("bak")
            try? fm.removeItem(at: backupURL)
            try? fm.copyItem(at: url, to: backupURL)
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
            try fm.removeItem(at: url)
        }
    }

    // MARK: - Instant Save States (.pxstate)

    public func listSaveStates(for gameID: UUID) -> [SaveStateRecord] {
        let indexURL = stateIndexURL(for: gameID)
        guard let data = try? Data(contentsOf: indexURL),
              let records = try? decoder.decode([SaveStateRecord].self, from: data) else {
            return []
        }
        return records.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func latestSaveState(for gameID: UUID) -> SaveStateRecord? {
        listSaveStates(for: gameID).first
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

        var records = listSaveStates(for: game.id)
        let now = Date()

        // Reuse existing record ID if overwriting the same slot (AutoSave, QuickSave, or numbered slot)
        let existingIndex = records.firstIndex(where: { $0.slot == slot })
        if let idx = existingIndex, records[idx].isLocked {
            throw SaveManagerError.stateIsLocked
        }
        let recordID = existingIndex.map { records[$0].id } ?? UUID()
        let createdAt = existingIndex.map { records[$0].createdAt } ?? now
        let resolvedLabel = label ?? existingIndex.map { records[$0].label } ?? defaultLabel(for: slot)

        let stateFileName = "\(recordID.uuidString).pxstate"
        let envelopeData = try packEnvelope(
            rawState: rawState,
            systemID: game.system.rawValue,
            coreID: coreID,
            romSHA256: game.sha256,
            savedAt: now
        )
        let stateURL = dir.appendingPathComponent(stateFileName)
        try envelopeData.write(to: stateURL, options: .atomic)

        var thumbName: String? = existingIndex.flatMap { records[$0].thumbnailFileName }
        if let png = thumbnailPNG, !png.isEmpty {
            let name = "\(recordID.uuidString).png"
            try png.write(to: dir.appendingPathComponent(name), options: .atomic)
            thumbName = name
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

        if let idx = existingIndex {
            records[idx] = record
        } else {
            records.append(record)
        }
        try persistStateIndex(records, for: game.id)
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
        var records = listSaveStates(for: record.gameID)
        guard let idx = records.firstIndex(where: { $0.id == record.id }) else { return record }
        if !trimmed.isEmpty {
            records[idx].label = trimmed
        }
        try persistStateIndex(records, for: record.gameID)
        return records[idx]
    }

    public func toggleLock(record: SaveStateRecord) throws -> SaveStateRecord {
        var records = listSaveStates(for: record.gameID)
        guard let idx = records.firstIndex(where: { $0.id == record.id }) else { return record }
        records[idx].isLocked.toggle()
        try persistStateIndex(records, for: record.gameID)
        return records[idx]
    }

    public func deleteState(_ record: SaveStateRecord) throws {
        var records = listSaveStates(for: record.gameID)
        if let existing = records.first(where: { $0.id == record.id }), existing.isLocked {
            throw SaveManagerError.stateIsLocked
        }
        records.removeAll { $0.id == record.id }
        let fm = FileManager.default
        try? fm.removeItem(at: stateFileURL(for: record))
        if let thumbURL = thumbnailURL(for: record) {
            try? fm.removeItem(at: thumbURL)
        }
        try persistStateIndex(records, for: record.gameID)
    }

    /// Returns the next unused manual slot number (starting at 1).
    public func nextAvailableManualSlot(for gameID: UUID) -> Int {
        let used = Set(listSaveStates(for: gameID).map(\.slot))
        var slot = 1
        while used.contains(slot) { slot += 1 }
        return slot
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

    private func unpackEnvelope(_ data: Data) throws -> (SaveStateEnvelopeMeta, Data) {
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

        if (flags & Self.flagCompressed) != 0 {
            guard let decompressed = decompressZlib(payloadSlice, expectedSize: meta.uncompressedSize) else {
                throw SaveManagerError.decompressionFailed
            }
            return (meta, decompressed)
        } else {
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
