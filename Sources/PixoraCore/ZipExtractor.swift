import Foundation
import Compression

public struct ZipEntry: Sendable {
    public let fileName: String
    public let relativePath: String
    public let data: Data
}

public enum ZipExtractorError: Error, LocalizedError, Sendable {
    case invalidArchive
    case unsupportedCompression(UInt16)
    case decompressionFailed
    case entryTooLarge(String)

    public var errorDescription: String? {
        switch self {
        case .invalidArchive: return "Invalid or corrupted ZIP archive."
        case .unsupportedCompression(let method): return "Unsupported ZIP compression method (\(method))."
        case .decompressionFailed: return "Failed to decompress ZIP entry."
        case .entryTooLarge(let name): return "ZIP entry exceeds safety size limit: \(name)"
        }
    }
}

/// Zero-dependency ZIP reader supporting Store (0) and Deflate (8) via Apple's Compression framework.
public enum ZipExtractor {
    private static let maxUncompressedBytes = 128 * 1024 * 1024 // 128 MB safety cap per ROM

    public static func extractEntries(from archiveData: Data) throws -> [ZipEntry] {
        let bytes = [UInt8](archiveData)
        guard bytes.count >= 22 else { throw ZipExtractorError.invalidArchive }

        // Locate End of Central Directory (EOCD) signature 0x06054b50
        let minOffset = max(0, bytes.count - 65557)
        var eocdOffset: Int?
        var idx = bytes.count - 22
        while idx >= minOffset {
            if bytes[idx] == 0x50 && bytes[idx + 1] == 0x4B &&
               bytes[idx + 2] == 0x05 && bytes[idx + 3] == 0x06 {
                eocdOffset = idx
                break
            }
            idx -= 1
        }
        guard let eocd = eocdOffset else { throw ZipExtractorError.invalidArchive }

        let totalEntries = Int(readUInt16(bytes, eocd + 10))
        let cdOffset = Int(readUInt32(bytes, eocd + 16))
        guard cdOffset >= 0, cdOffset < bytes.count else { throw ZipExtractorError.invalidArchive }

        var results: [ZipEntry] = []
        var totalSize = 0
        var cursor = cdOffset

        for _ in 0..<totalEntries {
            guard cursor + 46 <= bytes.count, readUInt32(bytes, cursor) == 0x02014B50 else {
                throw ZipExtractorError.invalidArchive
            }

            let compressionMethod = readUInt16(bytes, cursor + 10)
            let compressedSize = Int(readUInt32(bytes, cursor + 20))
            let uncompressedSize = Int(readUInt32(bytes, cursor + 24))
            let nameLen = Int(readUInt16(bytes, cursor + 28))
            let extraLen = Int(readUInt16(bytes, cursor + 30))
            let commentLen = Int(readUInt16(bytes, cursor + 32))
            let localHeaderOffset = Int(readUInt32(bytes, cursor + 42))

            guard cursor + 46 + nameLen <= bytes.count else { throw ZipExtractorError.invalidArchive }
            let rawName = String(bytes: bytes[(cursor + 46)..<(cursor + 46 + nameLen)], encoding: .utf8) ?? ""
            cursor += 46 + nameLen + extraLen + commentLen

            // Skip directories and macOS resource forks
            let hiddenMember = rawName.split(separator: "/").contains { $0.hasPrefix(".") && $0 != "." && $0 != ".." }
            if rawName.hasSuffix("/") || rawName.contains("__MACOSX/") || hiddenMember {
                continue
            }
            // Strip any directory prefix to prevent path traversal
            let safeName = (rawName as NSString).lastPathComponent
            if safeName.isEmpty || safeName.hasPrefix(".") { continue }
            let relativePath = DiscSet.safePath(rawName) ? rawName : safeName

            totalSize += uncompressedSize
            guard uncompressedSize <= maxUncompressedBytes, totalSize <= 512 * 1024 * 1024 else {
                throw ZipExtractorError.entryTooLarge(safeName)
            }

            // Read local file header
            guard localHeaderOffset + 30 <= bytes.count,
                  readUInt32(bytes, localHeaderOffset) == 0x04034B50 else {
                throw ZipExtractorError.invalidArchive
            }
            let localNameLen = Int(readUInt16(bytes, localHeaderOffset + 26))
            let localExtraLen = Int(readUInt16(bytes, localHeaderOffset + 28))
            let dataStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            let dataEnd = dataStart + compressedSize
            guard dataEnd <= bytes.count else { throw ZipExtractorError.invalidArchive }

            let payloadSlice = Data(bytes[dataStart..<dataEnd])

            switch compressionMethod {
            case 0: // Stored
                guard payloadSlice.count == uncompressedSize else { throw ZipExtractorError.invalidArchive }
                results.append(ZipEntry(fileName: safeName, relativePath: relativePath, data: payloadSlice))
            case 8: // Raw Deflate (COMPRESSION_ZLIB in Apple Compression decodes raw deflate)
                let decoded = try inflateRawDeflate(payloadSlice, expectedSize: uncompressedSize)
                guard decoded.count == uncompressedSize else { throw ZipExtractorError.invalidArchive }
                results.append(ZipEntry(fileName: safeName, relativePath: relativePath, data: decoded))
            default:
                throw ZipExtractorError.unsupportedCompression(compressionMethod)
            }
        }

        return results
    }

    private static func inflateRawDeflate(_ compressed: Data, expectedSize: Int) throws -> Data {
        let capacity = max(expectedSize, 1024)
        var dst = Data(count: capacity)
        let decodedCount = dst.withUnsafeMutableBytes { dstBuf -> Int in
            compressed.withUnsafeBytes { srcBuf -> Int in
                guard let dstPtr = dstBuf.bindMemory(to: UInt8.self).baseAddress,
                      let srcPtr = srcBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(
                    dstPtr,
                    capacity,
                    srcPtr,
                    compressed.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard decodedCount > 0 else { throw ZipExtractorError.decompressionFailed }
        dst.count = decodedCount
        return dst
    }

    private static func readUInt16(_ b: [UInt8], _ o: Int) -> UInt16 {
        UInt16(b[o]) | (UInt16(b[o + 1]) << 8)
    }

    private static func readUInt32(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) |
        (UInt32(b[o + 1]) << 8) |
        (UInt32(b[o + 2]) << 16) |
        (UInt32(b[o + 3]) << 24)
    }
}
