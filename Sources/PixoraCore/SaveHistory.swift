import Foundation
import CryptoKit

public struct SaveVersion: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case battery, state }

    public let id: String
    public let kind: Kind
    public let system: ConsoleSystem
    public let romSHA256: String
    public let capturedFrom: String?
    public let label: String
    public let coreID: String?
    public let date: Date
    public let size: Int
    let thumbnailDigest: String?
    let slotKey: String
}

enum HistoryError: LocalizedError {
    case invalidVersion
    var errorDescription: String? { "The save version is incomplete or belongs to another game." }
}

/// Each version is an immutable directory. Publishing its staged directory keeps the payload,
/// preview and metadata together across retries. The game key is independent of the library UUID.
struct SaveHistory {
    let paths: PixoraPaths
    private let fm = FileManager.default

    static var thisDevice: String {
        #if os(iOS)
        return "iPhone"
        #else
        return "Mac"
        #endif
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func folder(_ game: GameEntry) throws -> URL {
        guard game.sha256.count == 64, game.sha256.utf8.allSatisfy({
            (48...57).contains($0) || (97...102).contains($0) || (65...70).contains($0)
        }) else { throw HistoryError.invalidVersion }
        return paths.savesDirectory.appendingPathComponent("History")
            .appendingPathComponent(game.system.rawValue).appendingPathComponent(game.sha256.lowercased())
    }

    func location(_ version: SaveVersion, game: GameEntry) throws -> URL {
        guard version.romSHA256 == game.sha256, version.system == game.system,
              version.id.count == 64, version.id.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else { throw HistoryError.invalidVersion }
        return try folder(game).appendingPathComponent(version.id)
    }

    func list(_ game: GameEntry) throws -> [SaveVersion] {
        let root = try folder(game)
        guard fm.fileExists(atPath: root.path) else { return [] }
        return try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            .map { url in
                let meta = try JSONDecoder().decode(SaveVersion.self, from: Data(contentsOf: url.appendingPathComponent("version.json")))
                guard try location(meta, game: game).lastPathComponent == url.lastPathComponent else { throw HistoryError.invalidVersion }
                return meta
            }.sorted(by: Self.newer)
    }

    private static func newer(_ lhs: SaveVersion, _ rhs: SaveVersion) -> Bool {
        lhs.date == rhs.date ? lhs.id > rhs.id : lhs.date > rhs.date
    }

    private static func identifier(kind: SaveVersion.Kind, payload: Data, slotKey: String) -> String {
        if kind == .battery { return digest(payload) }
        // Include slot identity when two slots were saved with identical envelope bytes.
        return digest(Data((digest(payload) + "/" + slotKey).utf8))
    }

    @discardableResult
    func capture(_ payload: Data, game: GameEntry, kind: SaveVersion.Kind, date: Date, label: String,
                 coreID: String? = nil, thumbnail: Data? = nil, slotKey: String = "", source: String = SaveHistory.thisDevice) throws -> String {
        guard !payload.isEmpty else { throw HistoryError.invalidVersion }
        let id = Self.identifier(kind: kind, payload: payload, slotKey: slotKey)
        let version = SaveVersion(id: id, kind: kind, system: game.system, romSHA256: game.sha256,
                                  capturedFrom: source, label: label, coreID: coreID, date: date, size: payload.count,
                                  thumbnailDigest: thumbnail.map(Self.digest), slotKey: slotKey)
        let dest = try location(version, game: game)
        if fm.fileExists(atPath: dest.path) { return id }
        try stage(at: dest) { dir in
            try payload.write(to: dir.appendingPathComponent("save"))
            if let thumbnail { try thumbnail.write(to: dir.appendingPathComponent("preview.png")) }
            try JSONEncoder().encode(version).write(to: dir.appendingPathComponent("version.json"))
        }
        return id
    }

    func read(_ version: SaveVersion, game: GameEntry) throws -> (Data, Data?) {
        let dir = try location(version, game: game)
        let stored = try JSONDecoder().decode(SaveVersion.self, from: Data(contentsOf: dir.appendingPathComponent("version.json")))
        guard stored == version else { throw HistoryError.invalidVersion }
        let data = try Data(contentsOf: dir.appendingPathComponent("save"), options: .mappedIfSafe)
        guard data.count == version.size, version.id == Self.identifier(kind: version.kind, payload: data, slotKey: version.slotKey)
        else { throw HistoryError.invalidVersion }
        let image = try version.thumbnailDigest.map { digest in
            let data = try Data(contentsOf: dir.appendingPathComponent("preview.png"))
            guard Self.digest(data) == digest else { throw HistoryError.invalidVersion }
            return data
        }
        return (data, image)
    }

    private func stage(at dest: URL, _ write: (URL) throws -> Void) throws {
        let tmp = dest.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        try write(tmp)
        do { try fm.moveItem(at: tmp, to: dest) }
        catch { if !fm.fileExists(atPath: dest.path) { throw error } }
    }

    private func retained(_ versions: [SaveVersion], protecting id: String? = nil) -> Set<String> {
        var ids = Set<String>()
        for (kind, count) in [(SaveVersion.Kind.battery, 12), (.state, 24)] {
            let group = versions.filter { $0.kind == kind }.sorted(by: Self.newer)
            if let id, group.contains(where: { $0.id == id }) {
                ids.insert(id)
                ids.formUnion(group.filter { $0.id != id }.prefix(count - 1).map(\.id))
            } else {
                ids.formUnion(group.prefix(count).map(\.id))
            }
        }
        return ids
    }

    func prune(_ game: GameEntry, protecting id: String? = nil) throws {
        let versions = try list(game)
        try prune(versions, keeping: retained(versions, protecting: id), game: game)
    }

    private func prune(_ versions: [SaveVersion], keeping ids: Set<String>, game: GameEntry) throws {
        for version in versions where !ids.contains(version.id) {
            try fm.removeItem(at: location(version, game: game))
        }
    }

    /// Reconcile the union before pruning either side. Missing versions from other devices survive
    /// equal modification dates and independently imported copies of the same ROM.
    func merge(with remote: SaveHistory, game: GameEntry, report: inout SyncReport) throws {
        let localItems = try list(game), remoteItems = try remote.list(game)
        let localIDs = Set(localItems.map(\.id)), remoteIDs = Set(remoteItems.map(\.id))
        let union = Dictionary((localItems + remoteItems).map { ($0.id, $0) },
                               uniquingKeysWith: { Self.newer($0, $1) ? $0 : $1 })
        let keep = retained(Array(union.values))
        for id in keep.subtracting(remoteIDs) {
            if let version = union[id] {
                try transfer(version, to: remote, game: game)
                report.uploadedFiles += 1
            }
        }
        for id in keep.subtracting(localIDs) {
            if let version = union[id] {
                try remote.transfer(version, to: self, game: game)
                report.downloadedFiles += 1
            }
        }
        try prune(localItems, keeping: keep, game: game)
        try remote.prune(remoteItems, keeping: keep, game: game)
    }

    private func transfer(_ version: SaveVersion, to dest: SaveHistory, game: GameEntry) throws {
        let (payload, preview) = try read(version, game: game)
        try dest.stage(at: dest.location(version, game: game)) { dir in
            try payload.write(to: dir.appendingPathComponent("save"))
            if let preview { try preview.write(to: dir.appendingPathComponent("preview.png")) }
            try JSONEncoder().encode(version).write(to: dir.appendingPathComponent("version.json"))
        }
    }
}
