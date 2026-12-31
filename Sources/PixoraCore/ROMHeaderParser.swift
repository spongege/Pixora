import Foundation
import CryptoKit

/// Parsed technical metadata extracted from a ROM binary.
public struct ParsedROMMetadata: Sendable, Equatable {
    public let system: ConsoleSystem
    public let sha256: String
    public let cleanTitle: String
    public let internalHeaderTitle: String?
    public let hasBatteryRAM: Bool
    public let mapperInfo: String?

    public init(
        system: ConsoleSystem,
        sha256: String,
        cleanTitle: String,
        internalHeaderTitle: String?,
        hasBatteryRAM: Bool,
        mapperInfo: String?
    ) {
        self.system = system
        self.sha256 = sha256
        self.cleanTitle = cleanTitle
        self.internalHeaderTitle = internalHeaderTitle
        self.hasBatteryRAM = hasBatteryRAM
        self.mapperInfo = mapperInfo
    }
}

public enum ROMParserError: Error, LocalizedError, Sendable {
    case unsupportedFormat(String)
    case corruptedHeader(String)
    case emptyFile

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext):
            return "Unsupported ROM format: .\(ext)"
        case .corruptedHeader(let reason):
            return "Invalid ROM header: \(reason)"
        case .emptyFile:
            return "ROM file is empty."
        }
    }
}

/// Inspects ROM binaries to detect console system, battery-RAM support, mapper details, and SHA-256.
public enum ROMHeaderParser {
    public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func parse(data: Data, fileName: String) throws -> ParsedROMMetadata {
        guard !data.isEmpty else { throw ROMParserError.emptyFile }

        let ext = (fileName as NSString).pathExtension.lowercased()
        guard let system = ConsoleSystem.detect(fileExtension: ext, headerData: data) else {
            throw ROMParserError.unsupportedFormat(ext)
        }

        let hash = sha256Hex(of: data)
        let cleanTitle = sanitizeDisplayTitle(from: fileName)

        switch system {
        case .nes:
            return try parseNES(data: data, hash: hash, cleanTitle: cleanTitle)
        case .gb, .gbc:
            return parseGameBoy(data: data, detectedSystem: system, hash: hash, cleanTitle: cleanTitle)
        case .gba:
            return parseGBA(data: data, hash: hash, cleanTitle: cleanTitle)
        case .snes:
            return parseSNES(data: data, hash: hash, cleanTitle: cleanTitle)
        case .genesis:
            return parseGenesis(data: data, hash: hash, cleanTitle: cleanTitle)
        case .chip8:
            return ParsedROMMetadata(
                system: .chip8,
                sha256: hash,
                cleanTitle: cleanTitle,
                internalHeaderTitle: nil,
                hasBatteryRAM: false,
                mapperInfo: "CHIP-8"
            )
        }
    }

    private static func parseNES(data: Data, hash: String, cleanTitle: String) throws -> ParsedROMMetadata {
        guard data.count >= 16,
              data[0] == 0x4E, data[1] == 0x45, data[2] == 0x53, data[3] == 0x1A else {
            throw ROMParserError.corruptedHeader("Missing iNES magic header (NES\\x1A)")
        }
        let prgBanks = Int(data[4])
        let chrBanks = Int(data[5])
        let flags6 = data[6]
        let flags7 = data[7]
        let mapper = (Int(flags6) >> 4) | (Int(flags7) & 0xF0)
        let hasBattery = (flags6 & 0x02) != 0
        let mapperDesc = "Mapper \(mapper) • PRG \(prgBanks * 16)KB • CHR \(chrBanks * 8)KB"

        return ParsedROMMetadata(
            system: .nes,
            sha256: hash,
            cleanTitle: cleanTitle,
            internalHeaderTitle: nil,
            hasBatteryRAM: hasBattery,
            mapperInfo: mapperDesc
        )
    }

    private static func parseGameBoy(
        data: Data,
        detectedSystem: ConsoleSystem,
        hash: String,
        cleanTitle: String
    ) -> ParsedROMMetadata {
        var headerTitle: String? = nil
        var hasBattery = false
        var mapperInfo: String? = nil
        var resolvedSystem = detectedSystem

        if data.count >= 0x150 {
            let cgbFlag = data[0x143]
            if cgbFlag == 0xC0 || cgbFlag == 0x80 {
                resolvedSystem = .gbc
            }
            let titleEnd = (cgbFlag == 0x80 || cgbFlag == 0xC0) ? 0x143 : 0x144
            let titleBytes = data[0x134..<titleEnd].prefix(while: { $0 != 0 })
            let rawTitle = String(bytes: titleBytes, encoding: .ascii)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let rawTitle, !rawTitle.isEmpty {
                headerTitle = rawTitle
            }

            let cartType = data[0x147]
            switch cartType {
            case 0x00: mapperInfo = "ROM Only"
            case 0x01: mapperInfo = "MBC1"
            case 0x02: mapperInfo = "MBC1+RAM"
            case 0x03: mapperInfo = "MBC1+RAM+Battery"; hasBattery = true
            case 0x05: mapperInfo = "MBC2"
            case 0x06: mapperInfo = "MBC2+Battery"; hasBattery = true
            case 0x0F, 0x10: mapperInfo = "MBC3+RTC+Battery"; hasBattery = true
            case 0x11, 0x12: mapperInfo = "MBC3"
            case 0x13: mapperInfo = "MBC3+RAM+Battery"; hasBattery = true
            case 0x19, 0x1A: mapperInfo = "MBC5"
            case 0x1B, 0x1E: mapperInfo = "MBC5+RAM+Battery"; hasBattery = true
            default: mapperInfo = String(format: "Cart 0x%02X", cartType)
            }
        }

        return ParsedROMMetadata(
            system: resolvedSystem,
            sha256: hash,
            cleanTitle: cleanTitle,
            internalHeaderTitle: headerTitle,
            hasBatteryRAM: hasBattery,
            mapperInfo: mapperInfo
        )
    }

    private static func parseGBA(data: Data, hash: String, cleanTitle: String) -> ParsedROMMetadata {
        var headerTitle: String? = nil
        var code: String? = nil
        if data.count >= 0xB0 {
            let titleBytes = data[0xA0..<0xAC].prefix(while: { $0 != 0 })
            headerTitle = String(bytes: titleBytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces)
            code = String(bytes: data[0xAC..<0xB0], encoding: .ascii)
        }
        return ParsedROMMetadata(
            system: .gba,
            sha256: hash,
            cleanTitle: cleanTitle,
            internalHeaderTitle: headerTitle,
            hasBatteryRAM: true,
            mapperInfo: code.map { "GBA • \($0)" } ?? "GBA"
        )
    }

    private static func parseSNES(data: Data, hash: String, cleanTitle: String) -> ParsedROMMetadata {
        let headerOffset = (data.count % 1024 == 512) ? 512 : 0
        var headerTitle: String? = nil
        for base in [0x7FC0, 0xFFC0] {
            let pos = headerOffset + base
            if data.count >= pos + 21 {
                let bytes = data[pos..<(pos + 21)]
                if bytes.allSatisfy({ $0 >= 0x20 && $0 <= 0x7E }),
                   let candidate = String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces),
                   !candidate.isEmpty {
                    headerTitle = candidate
                    break
                }
            }
        }
        return ParsedROMMetadata(
            system: .snes,
            sha256: hash,
            cleanTitle: cleanTitle,
            internalHeaderTitle: headerTitle,
            hasBatteryRAM: true,
            mapperInfo: "SNES"
        )
    }

    private static func parseGenesis(data: Data, hash: String, cleanTitle: String) -> ParsedROMMetadata {
        var headerTitle: String? = nil
        if data.count >= 0x180 {
            let bytes = data[0x150..<0x180]
            let trimmed = String(bytes: bytes, encoding: .ascii)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let trimmed, !trimmed.isEmpty {
                headerTitle = trimmed
            }
        }
        return ParsedROMMetadata(
            system: .genesis,
            sha256: hash,
            cleanTitle: cleanTitle,
            internalHeaderTitle: headerTitle,
            hasBatteryRAM: true,
            mapperInfo: "Mega Drive"
        )
    }

    /// Cleans common ROM archive filename conventions like "Game Title (USA) [!].nes" -> "Game Title".
    public static func sanitizeDisplayTitle(from fileName: String) -> String {
        var name = (fileName as NSString).deletingPathExtension
        // Strip bracketed and parenthesized region/revision tags
        let pattern = #"(\s*[\(\[][^\)\]]*[\)\]])+"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let range = NSRange(name.startIndex..., in: name)
            name = regex.stringByReplacingMatches(in: name, range: range, withTemplate: "")
        }
        name = name.replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? (fileName as NSString).deletingPathExtension : name
    }
}
