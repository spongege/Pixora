import Foundation

/// Standard retro controller button bitmask values (matches C99 core bit positions).
public enum RetroButton: Int, CaseIterable, Codable, Sendable, Hashable {
    case up     = 0
    case down   = 1
    case left   = 2
    case right  = 3
    case a      = 4
    case b      = 5
    case x      = 6
    case y      = 7
    case l      = 8
    case r      = 9
    case start  = 10
    case select = 11

    public var bitMask: UInt32 {
        UInt32(1) << UInt32(rawValue)
    }

    public var displayLabel: String {
        switch self {
        case .up:     return "Up"
        case .down:   return "Down"
        case .left:   return "Left"
        case .right:  return "Right"
        case .a:      return "A"
        case .b:      return "B"
        case .x:      return "X"
        case .y:      return "Y"
        case .l:      return "L"
        case .r:      return "R"
        case .start:  return "Start"
        case .select: return "Select"
        }
    }
}

/// Bitmask container for one player's controller state.
public struct ControllerState: OptionSet, Sendable, Equatable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let up     = ControllerState(rawValue: RetroButton.up.bitMask)
    public static let down   = ControllerState(rawValue: RetroButton.down.bitMask)
    public static let left   = ControllerState(rawValue: RetroButton.left.bitMask)
    public static let right  = ControllerState(rawValue: RetroButton.right.bitMask)
    public static let a      = ControllerState(rawValue: RetroButton.a.bitMask)
    public static let b      = ControllerState(rawValue: RetroButton.b.bitMask)
    public static let x      = ControllerState(rawValue: RetroButton.x.bitMask)
    public static let y      = ControllerState(rawValue: RetroButton.y.bitMask)
    public static let l      = ControllerState(rawValue: RetroButton.l.bitMask)
    public static let r      = ControllerState(rawValue: RetroButton.r.bitMask)
    public static let start  = ControllerState(rawValue: RetroButton.start.bitMask)
    public static let select = ControllerState(rawValue: RetroButton.select.bitMask)

    public mutating func set(_ button: RetroButton, pressed: Bool) {
        let mask = ControllerState(rawValue: button.bitMask)
        if pressed {
            insert(mask)
        } else {
            remove(mask)
        }
    }
}

/// A single imported game entry stored in the local Pixora library.
public struct GameEntry: Codable, Identifiable, Sendable, Hashable {
    public let id: UUID
    public var title: String
    public var system: ConsoleSystem
    public var romRelativePath: String
    public var originalFileName: String
    public var sha256: String
    public var fileSizeBytes: Int64
    public var dateAdded: Date
    public var lastPlayedAt: Date?
    public var playTimeSeconds: Double
    public var isFavorite: Bool
    public var artworkFileName: String?
    public var internalHeaderTitle: String?
    public var hasBatteryRAM: Bool
    public var mapperInfo: String?
    public var preferredCoreID: String?

    public init(
        id: UUID = UUID(),
        title: String,
        system: ConsoleSystem,
        romRelativePath: String,
        originalFileName: String,
        sha256: String,
        fileSizeBytes: Int64,
        dateAdded: Date = Date(),
        lastPlayedAt: Date? = nil,
        playTimeSeconds: Double = 0,
        isFavorite: Bool = false,
        artworkFileName: String? = nil,
        internalHeaderTitle: String? = nil,
        hasBatteryRAM: Bool = false,
        mapperInfo: String? = nil,
        preferredCoreID: String? = nil
    ) {
        self.id = id
        self.title = title
        self.system = system
        self.romRelativePath = romRelativePath
        self.originalFileName = originalFileName
        self.sha256 = sha256
        self.fileSizeBytes = fileSizeBytes
        self.dateAdded = dateAdded
        self.lastPlayedAt = lastPlayedAt
        self.playTimeSeconds = playTimeSeconds
        self.isFavorite = isFavorite
        self.artworkFileName = artworkFileName
        self.internalHeaderTitle = internalHeaderTitle
        self.hasBatteryRAM = hasBatteryRAM
        self.mapperInfo = mapperInfo
        self.preferredCoreID = preferredCoreID
    }
}

/// Metadata for a single instant save state (.pxstate).
public struct SaveStateRecord: Codable, Identifiable, Sendable, Hashable {
    public static let autoSaveSlot: Int = -1
    public static let quickSaveSlot: Int = 0

    public let id: UUID
    public let gameID: UUID
    public var slot: Int
    public var label: String
    public var fileName: String
    public var thumbnailFileName: String?
    public var coreID: String
    public var createdAt: Date
    public var updatedAt: Date
    public var sizeBytes: Int64
    public var isLocked: Bool

    public var isAutoSave: Bool { slot == Self.autoSaveSlot }
    public var isQuickSave: Bool { slot == Self.quickSaveSlot }

    public init(
        id: UUID = UUID(),
        gameID: UUID,
        slot: Int,
        label: String,
        fileName: String,
        thumbnailFileName: String? = nil,
        coreID: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        sizeBytes: Int64,
        isLocked: Bool = false
    ) {
        self.id = id
        self.gameID = gameID
        self.slot = slot
        self.label = label
        self.fileName = fileName
        self.thumbnailFileName = thumbnailFileName
        self.coreID = coreID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sizeBytes = sizeBytes
        self.isLocked = isLocked
    }

    private enum CodingKeys: String, CodingKey {
        case id, gameID, slot, label, fileName, thumbnailFileName, coreID, createdAt, updatedAt, sizeBytes, isLocked
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        gameID = try c.decode(UUID.self, forKey: .gameID)
        slot = try c.decode(Int.self, forKey: .slot)
        label = try c.decode(String.self, forKey: .label)
        fileName = try c.decode(String.self, forKey: .fileName)
        thumbnailFileName = try c.decodeIfPresent(String.self, forKey: .thumbnailFileName)
        coreID = try c.decode(String.self, forKey: .coreID)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        sizeBytes = try c.decode(Int64.self, forKey: .sizeBytes)
        isLocked = try c.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
    }
}

/// Status of a game's in-game battery RAM (.sav) file.
public struct BatterySaveInfo: Sendable, Equatable {
    public let gameID: UUID
    public let fileURL: URL
    public let exists: Bool
    public let sizeBytes: Int64
    public let modifiedAt: Date?

    public init(gameID: UUID, fileURL: URL, exists: Bool, sizeBytes: Int64, modifiedAt: Date?) {
        self.gameID = gameID
        self.fileURL = fileURL
        self.exists = exists
        self.sizeBytes = sizeBytes
        self.modifiedAt = modifiedAt
    }
}

/// Metal shader presentation filters.
public enum VideoFilter: String, CaseIterable, Codable, Identifiable, Sendable {
    case sharpPixel
    case crt
    case handheldLCD
    case smooth

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sharpPixel:  return "Sharp Pixel"
        case .crt:         return "Retro CRT"
        case .handheldLCD: return "Handheld LCD"
        case .smooth:      return "Smooth"
        }
    }

    public var shaderIndex: UInt32 {
        switch self {
        case .sharpPixel:  return 0
        case .crt:         return 1
        case .handheldLCD: return 2
        case .smooth:      return 3
        }
    }
}

/// Viewport aspect-ratio scaling behavior.
public enum AspectMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case nativeAspect
    case integerScale
    case fillScreen

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .nativeAspect: return "Original Aspect"
        case .integerScale: return "Integer Scale"
        case .fillScreen:   return "Fill Screen"
        }
    }
}

/// Sort order for the Game Library view.
public enum LibrarySortOrder: String, CaseIterable, Codable, Identifiable, Sendable {
    case recentlyPlayed
    case titleAscending
    case dateAdded
    case system

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .recentlyPlayed: return "Recently Played"
        case .titleAscending: return "Title (A–Z)"
        case .dateAdded:      return "Recently Added"
        case .system:         return "System"
        }
    }
}

/// Summary returned after importing one or more ROMs or archives.
public struct ImportSummary: Sendable {
    public var imported: [GameEntry] = []
    public var duplicates: [GameEntry] = []
    public var failed: [(fileName: String, reason: String)] = []

    public init() {}

    public var totalProcessed: Int {
        imported.count + duplicates.count + failed.count
    }
}
