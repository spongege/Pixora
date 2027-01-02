import Foundation

public enum GameReadiness: Equatable, Sendable {
    case ready
    case missingROM
    case discFile(String)
    case diskFirmware

    public var message: String {
        switch self {
        case .ready: return "Ready to play"
        case .missingROM: return "The library copy is missing. Select the original game to restore it."
        case .discFile(let name): return "Disc file needs repair: \(name). Select the original disc folder."
        case .diskFirmware: return "This disk game needs an 8 KB FDS firmware file (disksys.rom)."
        }
    }

    public static func check(_ game: GameEntry, paths: PixoraPaths) -> Self {
        let entry = paths.romURL(for: game)
        let name = entry.lastPathComponent
        if DiscSet.isManifest(name) {
            let dir = entry.deletingLastPathComponent().resolvingSymlinksInPath()
            var pending = [name]
            var visited = Set<String>()
            while let ref = pending.popLast() {
                guard visited.insert(ref).inserted else { continue }
                let file = dir.appendingPathComponent(ref)
                guard DiscSet.safePath(ref), file.resolvingSymlinksInPath().path == file.path,
                      let metadata = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                      metadata.isRegularFile == true, (metadata.fileSize ?? 0) > 0 else { return .discFile(ref) }
                if DiscSet.isManifest(ref) {
                    guard (metadata.fileSize ?? 0) <= 1024 * 1024,
                          let bytes = try? Data(contentsOf: file),
                          let next = try? DiscSet.references(in: bytes, path: ref) else { return .discFile(ref) }
                    pending += next
                }
            }
        } else if !FileManager.default.isReadableFile(atPath: entry.path) ||
                    (try? entry.resourceValues(forKeys: [.fileSizeKey]).fileSize) != Int(game.fileSizeBytes) {
            return .missingROM
        }
        if entry.pathExtension.lowercased() == "fds" {
            let firmware = paths.biosDirectory.appendingPathComponent("disksys.rom")
            if (try? firmware.resourceValues(forKeys: [.fileSizeKey]).fileSize) != 8192 { return .diskFirmware }
        }
        return .ready
    }

    public static func installDiskFirmware(from url: URL, paths: PixoraPaths) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize == 8192 else { throw FirmwareError.invalid }
        let data = try Data(contentsOf: url)
        guard data.count == 8192, data[8192 - 3] >= 0xe0 else { throw FirmwareError.invalid }
        try paths.ensureDirectoriesExist()
        try data.write(to: paths.biosDirectory.appendingPathComponent("disksys.rom"), options: .atomic)
    }

    private enum FirmwareError: LocalizedError {
        case invalid
        var errorDescription: String? { "Select a raw 8 KB FDS BIOS with a valid reset vector." }
    }
}
