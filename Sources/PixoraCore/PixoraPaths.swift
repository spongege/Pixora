import Foundation

/// Centralized, cross-platform filesystem layout for Pixora.
/// On iOS, stores under Documents/ so users can drop ROMs into Inbox/ or back up Saves via the Files app.
/// On macOS, stores under ~/Library/Application Support/Pixora/.
public struct PixoraPaths: Sendable {
    public let rootURL: URL

    public var inboxDirectory: URL        { rootURL.appendingPathComponent("Inbox", isDirectory: true) }
    public var romsDirectory: URL         { rootURL.appendingPathComponent("ROMs", isDirectory: true) }
    public var savesDirectory: URL        { rootURL.appendingPathComponent("Saves", isDirectory: true) }
    public var batterySavesDirectory: URL { savesDirectory.appendingPathComponent("Battery", isDirectory: true) }
    public var saveStatesDirectory: URL   { savesDirectory.appendingPathComponent("States", isDirectory: true) }
    public var artworkDirectory: URL      { rootURL.appendingPathComponent("Artwork", isDirectory: true) }
    public var screenshotsDirectory: URL  { rootURL.appendingPathComponent("Screenshots", isDirectory: true) }
    public var skinsDirectory: URL        { rootURL.appendingPathComponent("Skins", isDirectory: true) }
    public var backupsDirectory: URL      { rootURL.appendingPathComponent("Backups", isDirectory: true) }
    public var biosDirectory: URL         { rootURL.appendingPathComponent("BIOS", isDirectory: true) }
    public var coresDirectory: URL        { rootURL.appendingPathComponent("Cores", isDirectory: true) }
    public var libraryDirectory: URL      { rootURL.appendingPathComponent("Library", isDirectory: true) }
    public var cheatsDirectory: URL       { libraryDirectory.appendingPathComponent("Cheats", isDirectory: true) }
    public var libraryIndexURL: URL       { libraryDirectory.appendingPathComponent("library.json") }

    public init(rootURL: URL) {
        self.rootURL = rootURL
    }

    public static func defaultStorage() -> PixoraPaths {
        let fm = FileManager.default
        #if os(iOS)
        let base = fm.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        return PixoraPaths(rootURL: base)
        #else
        if let path = ProcessInfo.processInfo.environment["PIXORA_LIBRARY_ROOT"], path.hasPrefix("/") {
            return PixoraPaths(rootURL: URL(fileURLWithPath: path, isDirectory: true))
        }
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return PixoraPaths(rootURL: appSupport.appendingPathComponent("Pixora", isDirectory: true))
        #endif
    }

    public func ensureDirectoriesExist() throws {
        let fm = FileManager.default
        let dirs = [
            rootURL,
            inboxDirectory,
            romsDirectory,
            savesDirectory,
            batterySavesDirectory,
            saveStatesDirectory,
            artworkDirectory,
            screenshotsDirectory,
            skinsDirectory,
            backupsDirectory,
            biosDirectory,
            coresDirectory,
            libraryDirectory,
            cheatsDirectory
        ]
        for dir in dirs {
            if !fm.fileExists(atPath: dir.path) {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
        for system in ConsoleSystem.allCases {
            let sysDir = romsDirectory.appendingPathComponent(system.rawValue, isDirectory: true)
            if !fm.fileExists(atPath: sysDir.path) {
                try fm.createDirectory(at: sysDir, withIntermediateDirectories: true)
            }
        }
    }

    public func romURL(for game: GameEntry) -> URL {
        romsDirectory.appendingPathComponent(game.romRelativePath)
    }

    public func artworkURL(for game: GameEntry) -> URL? {
        guard let name = game.artworkFileName else { return nil }
        return artworkDirectory.appendingPathComponent(name)
    }

    public func saveStateDirectory(for gameID: UUID) -> URL {
        saveStatesDirectory.appendingPathComponent(gameID.uuidString, isDirectory: true)
    }

    public func cheatsFileURL(for gameID: UUID) -> URL {
        cheatsDirectory.appendingPathComponent("\(gameID.uuidString).json")
    }

    public func batterySaveURL(for game: GameEntry) -> URL {
        batterySavesDirectory.appendingPathComponent("\(game.sha256.prefix(16))_\(game.system.rawValue).sav")
    }

    /// Computes total disk usage in bytes under Pixora's data root.
    public func totalStorageBytes() -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize else { continue }
            total += Int64(size)
        }
        return total
    }
}
