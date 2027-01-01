import Foundation

/// Standard retro controller button bitmask values (matches C11 core bit positions).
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
    case l2     = 12
    case r2     = 13
    case l3     = 14
    case r3     = 15
    case cUp    = 16
    case cDown  = 17
    case cLeft  = 18
    case cRight = 19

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
        case .l2:     return "L2 / Z"
        case .r2:     return "R2"
        case .l3:     return "L3"
        case .r3:     return "R3"
        case .cUp:    return "C-Up"
        case .cDown:  return "C-Down"
        case .cLeft:  return "C-Left"
        case .cRight: return "C-Right"
        }
    }
}

/// Bitmask container for one player's digital controller state.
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
    public static let l2     = ControllerState(rawValue: RetroButton.l2.bitMask)
    public static let r2     = ControllerState(rawValue: RetroButton.r2.bitMask)
    public static let l3     = ControllerState(rawValue: RetroButton.l3.bitMask)
    public static let r3     = ControllerState(rawValue: RetroButton.r3.bitMask)
    public static let cUp    = ControllerState(rawValue: RetroButton.cUp.bitMask)
    public static let cDown  = ControllerState(rawValue: RetroButton.cDown.bitMask)
    public static let cLeft  = ControllerState(rawValue: RetroButton.cLeft.bitMask)
    public static let cRight = ControllerState(rawValue: RetroButton.cRight.bitMask)

    public mutating func set(_ button: RetroButton, pressed: Bool) {
        let mask = ControllerState(rawValue: button.bitMask)
        if pressed {
            insert(mask)
        } else {
            remove(mask)
        }
    }
}

/// Continuous dual analog stick axes (-32767...32767; +X right, +Y down).
public struct AnalogStickState: Sendable, Equatable {
    public var lx: Int16
    public var ly: Int16
    public var rx: Int16
    public var ry: Int16

    public static let zero = AnalogStickState(lx: 0, ly: 0, rx: 0, ry: 0)

    public init(lx: Int16 = 0, ly: Int16 = 0, rx: Int16 = 0, ry: Int16 = 0) {
        self.lx = lx
        self.ly = ly
        self.rx = rx
        self.ry = ry
    }
}

/// Normalized pointer/touchscreen state (-32767...32767 across full framebuffer) for Nintendo DS.
public struct TouchPointerState: Sendable, Equatable {
    public var x: Int16
    public var y: Int16
    public var isPressed: Bool

    public static let released = TouchPointerState(x: 0, y: 0, isPressed: false)

    public init(x: Int16 = 0, y: Int16 = 0, isPressed: Bool = false) {
        self.x = x
        self.y = y
        self.isPressed = isPressed
    }
}

/// Optional per-game emulation & display overrides (nil fields inherit global AppSettings).
public struct GameOverrides: Codable, Sendable, Hashable {
    public var videoFilter: VideoFilter?
    public var aspectMode: AspectMode?
    public var dmgPalette: DMGPalette?
    public var dsScreenLayout: DSScreenLayout?
    public var fastForwardMultiplier: Int?
    public var autoLoadOnLaunch: Bool?
    public var preferredCoreID: String?

    public init(
        videoFilter: VideoFilter? = nil,
        aspectMode: AspectMode? = nil,
        dmgPalette: DMGPalette? = nil,
        dsScreenLayout: DSScreenLayout? = nil,
        fastForwardMultiplier: Int? = nil,
        autoLoadOnLaunch: Bool? = nil,
        preferredCoreID: String? = nil
    ) {
        self.videoFilter = videoFilter
        self.aspectMode = aspectMode
        self.dmgPalette = dmgPalette
        self.dsScreenLayout = dsScreenLayout
        self.fastForwardMultiplier = fastForwardMultiplier
        self.autoLoadOnLaunch = autoLoadOnLaunch
        self.preferredCoreID = preferredCoreID
    }

    public var isEmpty: Bool {
        videoFilter == nil && aspectMode == nil && dmgPalette == nil &&
        dsScreenLayout == nil && fastForwardMultiplier == nil &&
        autoLoadOnLaunch == nil && preferredCoreID == nil
    }
}

/// Built-in switchable virtual handheld controller skin themes for iPhone.
public enum ControllerSkinTheme: String, CaseIterable, Codable, Identifiable, Sendable {
    case nightAtlas
    case relayWorks
    case classicHardware
    case midnightStealth
    case translucentRetro
    case minimalistGlass

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .nightAtlas:       return "Night Atlas"
        case .relayWorks:       return "Relay Works"
        case .classicHardware:  return "Original Console"
        case .midnightStealth:  return "Midnight Stealth"
        case .translucentRetro: return "Atomic Translucent"
        case .minimalistGlass:  return "Minimalist Glass"
        }
    }
}

/// User-importable custom skin pack descriptor (JSON or `.pxskin` ZIP bundle).
public struct CustomSkinDescriptor: Codable, Identifiable, Sendable, Hashable {
    public let id: String
    public var name: String
    public var systemRawValue: String? // nil = applies to all systems
    public var deckHex: String
    public var dpadHex: String
    public var buttonAHex: String
    public var buttonBHex: String
    public var accentHex: String
    public var backgroundImageFileName: String?

    public init(
        id: String = UUID().uuidString,
        name: String,
        systemRawValue: String? = nil,
        deckHex: String = "#161A22",
        dpadHex: String = "#2E3442",
        buttonAHex: String = "#F5AD3D",
        buttonBHex: String = "#D9434E",
        accentHex: String = "#48D69E",
        backgroundImageFileName: String? = nil
    ) {
        self.id = id
        self.name = name
        self.systemRawValue = systemRawValue
        self.deckHex = deckHex
        self.dpadHex = dpadHex
        self.buttonAHex = buttonAHex
        self.buttonBHex = buttonBHex
        self.accentHex = accentHex
        self.backgroundImageFileName = backgroundImageFileName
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
    public var catalogFingerprint: String?
    public var crc32: String?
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
    public var overrides: GameOverrides?
    public var collections: [String]?

    public init(
        id: UUID = UUID(),
        title: String,
        system: ConsoleSystem,
        romRelativePath: String,
        originalFileName: String,
        sha256: String,
        crc32: String? = nil,
        fileSizeBytes: Int64,
        dateAdded: Date = Date(),
        lastPlayedAt: Date? = nil,
        playTimeSeconds: Double = 0,
        isFavorite: Bool = false,
        artworkFileName: String? = nil,
        internalHeaderTitle: String? = nil,
        hasBatteryRAM: Bool = false,
        mapperInfo: String? = nil,
        preferredCoreID: String? = nil,
        overrides: GameOverrides? = nil,
        collections: [String]? = nil
    ) {
        self.id = id
        self.title = title
        self.system = system
        self.romRelativePath = romRelativePath
        self.originalFileName = originalFileName
        self.sha256 = sha256
        self.crc32 = crc32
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
        self.overrides = overrides
        self.collections = collections
    }
}

/// Supported cheat code formats for retro systems.
public enum CheatFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case gameGenie
    case actionReplay
    case gameShark
    case codeBreaker
    case raw

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gameGenie:    return "Game Genie"
        case .actionReplay: return "Action Replay"
        case .codeBreaker:  return "CodeBreaker"
        case .gameShark:    return "GameShark"
        case .raw:          return "Raw Address"
        }
    }
}

/// Per-game cheat entry persisted locally and applied live to the running core.
public struct CheatCode: Codable, Identifiable, Sendable, Hashable {
    public let id: UUID
    public let gameID: UUID
    public var name: String
    public var code: String
    public var format: CheatFormat
    public var isEnabled: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        gameID: UUID,
        name: String,
        code: String,
        format: CheatFormat = .gameGenie,
        isEnabled: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.gameID = gameID
        self.name = name
        self.code = code
        self.format = format
        self.isEnabled = isEnabled
        self.createdAt = createdAt
    }
}

/// Metadata for a single instant save state (.pxstate).
public struct SaveStateRecord: Codable, Identifiable, Sendable, Hashable {
    public static let autoSaveSlot: Int = -1
    public static let previousAutoSaveSlot: Int = -2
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

    public var isAutoSave: Bool { slot == Self.autoSaveSlot || slot == Self.previousAutoSaveSlot }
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

    mutating func add(_ result: (entry: GameEntry, isDuplicate: Bool)) {
        if result.isDuplicate { duplicates.append(result.entry) } else { imported.append(result.entry) }
    }

    public var singlePlayableGame: GameEntry? {
        let games = imported + duplicates
        guard failed.isEmpty, let first = games.first, games.allSatisfy({ $0.id == first.id }) else { return nil }
        return first
    }
}
