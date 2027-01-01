import CryptoKit
import Foundation
import SQLite3

public enum CollectionResources {
    public static var directory: URL? {
        Bundle.main.url(forResource: "Collection", withExtension: nil)
            ?? Bundle.module.url(forResource: "Collection", withExtension: nil)
    }
}

public struct CatalogEdition: Sendable {
    public let system: ConsoleSystem
    public let fingerprint: String
    public let name: String

    public var title: String { ROMHeaderParser.sanitizeDisplayTitle(from: name + ".rom") }
}

public struct CatalogCheat: Identifiable, Sendable {
    public let name: String
    public let code: String
    public let format: CheatFormat
    public var id: String { code }

    public func matches(_ other: String) -> Bool {
        func tokens(_ value: String) -> String {
            value.uppercased().filter { !$0.isWhitespace && $0 != "+" }
        }
        return tokens(code) == tokens(other)
    }
}

/// The catalog identifies exact cartridge editions independently of filenames and library save identifiers.
public enum ROMCatalog {
    private static func query(_ sql: String, _ parameters: [String]) -> [[String]] {
        guard let file = CollectionResources.directory?.appendingPathComponent("catalog.sqlite") else { return [] }
        var db: OpaquePointer?
        let status = sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil)
        defer { sqlite3_close(db) }
        guard status == SQLITE_OK else { return [] }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        for (offset, value) in parameters.enumerated() {
            guard sqlite3_bind_text(stmt, Int32(offset + 1), value, -1,
                                    unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK else { return [] }
        }
        var rows: [[String]] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append((0..<sqlite3_column_count(stmt)).map { String(cString: sqlite3_column_text(stmt, $0)) })
        }
        return rows
    }

    public static func edition(system: ConsoleSystem, fingerprint: String) -> CatalogEdition? {
        guard let name = query("SELECT name FROM edition WHERE system=? AND sha1=?",
                               [system.rawValue, fingerprint]).first?.first else { return nil }
        return CatalogEdition(system: system, fingerprint: fingerprint, name: name)
    }

    public static func match(system: ConsoleSystem, data: Data) -> CatalogEdition? {
        guard system != .chip8, system != .ps1 else { return nil }
        func identify(_ bytes: Data) -> CatalogEdition? {
            let id = Insecure.SHA1.hash(data: bytes).map { String(format: "%02X", $0) }.joined()
            return edition(system: system, fingerprint: id)
        }
        if let full = identify(data) { return full }
        if system == .nes, data.count > 16, data.starts(with: [0x4e, 0x45, 0x53, 0x1a]), data[data.startIndex + 6] & 4 == 0 {
            return identify(data.dropFirst(16))
        }
        if system == .snes, data.count > 32768, data.count % 32768 == 512 {
            return identify(data.dropFirst(512))
        }
        return nil
    }

    public static func edition(for game: GameEntry, paths: PixoraPaths) -> CatalogEdition? {
        if let key = game.catalogFingerprint { return edition(system: game.system, fingerprint: key) }
        guard game.system != .chip8, game.system != .ps1,
              let data = try? Data(contentsOf: paths.romURL(for: game), options: .mappedIfSafe) else { return nil }
        return match(system: game.system, data: data)
    }

    public static func cheatCount(for edition: CatalogEdition) -> Int {
        let count = query("SELECT COUNT(*) FROM assist WHERE system=? AND name=?",
                          [edition.system.rawValue, edition.name]).first?.first
        return count.flatMap(Int.init) ?? 0
    }

    public static func cheats(for edition: CatalogEdition) -> [CatalogCheat] {
        query("SELECT label,code,format FROM assist WHERE system=? AND name=? ORDER BY label COLLATE NOCASE,code",
              [edition.system.rawValue, edition.name]).compactMap { row in
            guard let format = CheatFormat(rawValue: row[2]) else { return nil }
            return CatalogCheat(name: row[0], code: row[1], format: format)
        }
    }
}
