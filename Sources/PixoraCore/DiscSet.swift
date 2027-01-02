import CryptoKit
import Foundation

/// A playlist or cue sheet and exactly the files needed to open it in the core.
struct DiscSet {
    enum ReadError: LocalizedError {
        case missing(String), invalid(String), needsCompanions
        var errorDescription: String? {
            switch self {
            case .missing(let file): return "Missing disc file “\(file)”. Import the folder containing all tracks and discs."
            case .invalid(let file): return "Invalid disc reference in “\(file)”. Use relative paths within the game folder."
            case .needsCompanions: return "Import the cue sheet or playlist with its disc files in a folder or ZIP."
            }
        }
    }

    let entryName: String
    let files: [String: Data]
    let digest: String

    static func isManifest(_ name: String) -> Bool {
        ["m3u", "cue"].contains((name as NSString).pathExtension.lowercased())
    }

    static func safePath(_ path: String) -> Bool {
        !path.isEmpty && !path.contains(":") && !path.contains("\\") &&
        path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
            !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix(".")
        }
    }

    static func references(in data: Data, path: String) throws -> [String] {
        guard data.count <= 1024 * 1024, let text = String(data: data, encoding: .utf8) else {
            throw ReadError.invalid(path)
        }
        let playlist = (path as NSString).pathExtension.lowercased() == "m3u"
        let directory = (path as NSString).deletingLastPathComponent
        var references: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{feff}")))
            if line.isEmpty || line.hasPrefix("#") { continue }
            let ref: String
            if playlist {
                ref = line
                guard ["cue", "chd", "iso", "pbp", "bin", "img"].contains((ref as NSString).pathExtension.lowercased()) else {
                    throw ReadError.invalid(path)
                }
            } else {
                let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
                guard parts.first?.uppercased() == "FILE" else { continue }
                guard parts.count == 2, let type = parts[1].lastIndex(where: \.isWhitespace) else { throw ReadError.invalid(path) }
                ref = parts[1][..<type].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                guard ["bin", "wav", "iso", "img", "aif", "aiff", "mp3", "flac"].contains((ref as NSString).pathExtension.lowercased()) else {
                    throw ReadError.invalid(path)
                }
            }
            guard safePath(ref) else { throw ReadError.invalid(path) }
            references.append(directory.isEmpty ? ref : directory + "/" + ref)
        }
        guard !references.isEmpty else { throw ReadError.invalid(path) }
        return references
    }

    init(entryName: String, read: (String) throws -> Data) throws {
        var files: [String: Data] = [:]
        var pending = [entryName]
        while let path = pending.popLast() {
            guard Self.safePath(path) else { throw ReadError.invalid(path) }
            if files[path] != nil { continue }
            let data = try read(path)
            guard !data.isEmpty else { throw ReadError.missing(path) }
            files[path] = data
            if Self.isManifest(path) { pending += try Self.references(in: data, path: path) }
        }
        var hash = SHA256()
        for path in files.keys.sorted() {
            hash.update(data: Data(path.utf8))
            hash.update(data: Data([0]))
            hash.update(data: Data(SHA256.hash(data: files[path]!)))
        }
        self.entryName = entryName
        self.files = files
        self.digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
