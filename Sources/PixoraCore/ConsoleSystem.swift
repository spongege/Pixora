import Foundation

/// Button layout profile used by on-screen handheld skins and controller mapping UI.
public enum ControlProfile: String, Codable, Sendable {
    case twoButton        // D-Pad + A, B, Start, Select (NES, GB, GBC, SMS, GG, PCE)
    case fourButtonLR     // D-Pad + A, B, X, Y, L, R, Start, Select (SNES)
    case handheldLR       // D-Pad + A, B, L, R, Start, Select (GBA)
    case n64              // Analog Stick + D-Pad + A, B, C-Up/Down/Left/Right, Z, L, R, Start
    case dualScreen       // Dual-Screen + Touch + D-Pad + A, B, X, Y, L, R, Start, Select, Mic (NDS)
    case segaSixButton    // D-Pad + A, B, C, X, Y, Z, Start, Mode (Genesis / Mega Drive)
    case playstation      // D-Pad + Analog + Cross/Circle/Square/Triangle + L1/R1/L2/R2 + Start/Select (PS1)
    case chip8Compact     // D-Pad + A, B, Start, Select mapped to common CHIP-8 keys
}

/// Nintendo DS dual-screen presentation mode (mapped live to melonDS core options).
public enum DSScreenLayout: String, CaseIterable, Codable, Identifiable, Sendable {
    case topBottom
    case leftRight
    case bottomTop
    case topOnly
    case bottomOnly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .topBottom:  return "Top / Bottom"
        case .leftRight:  return "Side by Side"
        case .bottomTop:  return "Swap Screens"
        case .topOnly:    return "Top Only"
        case .bottomOnly: return "Bottom Only"
        }
    }

    public var melondsOptionValue: String {
        switch self {
        case .topBottom:  return "Top/Bottom"
        case .leftRight:  return "Left/Right"
        case .bottomTop:  return "Bottom/Top"
        case .topOnly:    return "Top Only"
        case .bottomOnly: return "Bottom Only"
        }
    }

    public var aspectRatio: Double {
        switch self {
        case .topBottom, .bottomTop: return 256.0 / 384.0
        case .leftRight:             return 512.0 / 192.0
        case .topOnly, .bottomOnly:  return 256.0 / 192.0
        }
    }
}

/// Classic Game Boy (DMG) colorization palette presets applied live to GB cores.
public enum DMGPalette: String, CaseIterable, Codable, Identifiable, Sendable {
    case classicDMG
    case pocketGrey
    case warmAmber
    case pastelColor
    case midnight

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .classicDMG:  return "Original DMG Green"
        case .pocketGrey:  return "Game Boy Pocket"
        case .warmAmber:   return "Warm Amber"
        case .pastelColor: return "GBC Pastel"
        case .midnight:    return "Midnight Indigo"
        }
    }

    public var gambattePaletteName: String {
        switch self {
        case .classicDMG:  return "GB - DMG"
        case .pocketGrey:  return "GB - Pocket"
        case .warmAmber:   return "Special 1"
        case .pastelColor: return "GBC - Pastel Mix"
        case .midnight:    return "GBC - Dark Blue"
        }
    }
}

/// Supported retro console and handheld systems — all 13 playable zero-config out of the box.
public enum ConsoleSystem: String, CaseIterable, Codable, Identifiable, Sendable, Hashable {
    case nes
    case snes
    case n64
    case gb
    case gbc
    case gba
    case nds
    case genesis
    case ps1
    case sms
    case gg
    case pce
    case chip8

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .nes:     return "Nintendo Entertainment System"
        case .snes:    return "Super Nintendo"
        case .n64:     return "Nintendo 64"
        case .gb:      return "Game Boy"
        case .gbc:     return "Game Boy Color"
        case .gba:     return "Game Boy Advance"
        case .nds:     return "Nintendo DS"
        case .genesis: return "Sega Genesis / Mega Drive"
        case .ps1:     return "PlayStation"
        case .sms:     return "Sega Master System"
        case .gg:      return "Sega Game Gear"
        case .pce:     return "PC Engine / TurboGrafx-16"
        case .chip8:   return "CHIP-8"
        }
    }

    public var shortName: String {
        switch self {
        case .nes:     return "NES"
        case .snes:    return "SNES"
        case .n64:     return "N64"
        case .gb:      return "GB"
        case .gbc:     return "GBC"
        case .gba:     return "GBA"
        case .nds:     return "DS"
        case .genesis: return "MD"
        case .ps1:     return "PS1"
        case .sms:     return "SMS"
        case .gg:      return "GG"
        case .pce:     return "PCE"
        case .chip8:   return "CHIP-8"
        }
    }

    public var manufacturer: String {
        switch self {
        case .nes, .snes, .n64, .gb, .gbc, .gba, .nds: return "Nintendo"
        case .genesis, .sms, .gg:                      return "Sega"
        case .ps1:                                     return "Sony"
        case .pce:                                     return "NEC"
        case .chip8:                                   return "Homebrew"
        }
    }

    public var releaseYear: Int {
        switch self {
        case .chip8:   return 1977
        case .nes:     return 1983
        case .sms:     return 1985
        case .pce:     return 1987
        case .genesis: return 1988
        case .gb:      return 1989
        case .snes:    return 1990
        case .gg:      return 1990
        case .ps1:     return 1994
        case .n64:     return 1996
        case .gbc:     return 1998
        case .gba:     return 2001
        case .nds:     return 2004
        }
    }

    public var supportedExtensions: [String] {
        switch self {
        case .nes:     return ["nes", "unf", "unif", "fds"]
        case .snes:    return ["sfc", "smc", "fig", "swc"]
        case .n64:     return ["n64", "z64", "v64"]
        case .gb:      return ["gb"]
        case .gbc:     return ["gbc", "cgb"]
        case .gba:     return ["gba"]
        case .nds:     return ["nds"]
        case .genesis: return ["md", "gen", "smd", "68k"]
        case .ps1:     return ["chd", "pbp", "cue", "iso", "m3u"]
        case .sms:     return ["sms"]
        case .gg:      return ["gg"]
        case .pce:     return ["pce"]
        case .chip8:   return ["ch8", "c8"]
        }
    }

    public static var allSupportedExtensions: Set<String> {
        var result = Set<String>(["zip"])
        for sys in allCases {
            result.formUnion(sys.supportedExtensions)
        }
        return result
    }

    public var nativeWidth: Int {
        switch self {
        case .nes, .snes, .nds, .sms, .pce: return 256
        case .n64, .genesis, .ps1:          return 320
        case .gb, .gbc, .gg:                return 160
        case .gba:                          return 240
        case .chip8:                        return 128
        }
    }

    public var nativeHeight: Int {
        switch self {
        case .nes, .n64, .ps1, .pce: return 240
        case .snes, .genesis:        return 224
        case .gb, .gbc, .gg:         return 144
        case .gba:                   return 160
        case .nds:                   return 384
        case .sms:                   return 192
        case .chip8:                 return 64
        }
    }

    public var displayAspectRatio: Double {
        switch self {
        case .nes, .snes, .n64, .genesis, .ps1, .sms, .pce: return 4.0 / 3.0
        case .gb, .gbc, .gg:                                return 160.0 / 144.0
        case .gba:                                          return 240.0 / 160.0
        case .nds:                                          return 256.0 / 384.0
        case .chip8:                                        return 2.0
        }
    }

    /// Authentic retail box-art aspect ratio (width / height) for curated shelf grids.
    public var coverAspectRatio: Double {
        switch self {
        case .nes, .genesis, .sms: return 0.72
        case .snes, .n64:          return 1.35
        case .gb, .gbc, .gba, .gg: return 1.0
        case .nds:                 return 1.10
        case .ps1, .pce, .chip8:   return 1.0
        }
    }

    /// True if Pixora ships an in-process C11 fallback core even before bundled dynamic cores are built.
    public var hasBuiltInCore: Bool {
        switch self {
        case .nes, .gb, .gbc, .chip8: return true
        default: return false
        }
    }

    /// Bundled production core identifiers searched inside Pixora.app/Frameworks/ and user Cores/.
    public var externalCoreCandidates: [String] {
        switch self {
        case .nes:                return ["fceumm_libretro", "nestopia_libretro"]
        case .snes:               return ["snes9x_libretro", "bsnes_libretro"]
        case .n64:                return ["parallel_n64_libretro", "mupen64plus_next_libretro"]
        case .gb, .gbc:           return ["gambatte_libretro", "sameboy_libretro", "mgba_libretro"]
        case .gba:                return ["vba_next_libretro", "mgba_libretro", "gpsp_libretro"]
        case .nds:                return ["melonds_libretro", "desmume_libretro"]
        case .genesis, .sms, .gg: return ["genesis_plus_gx_libretro", "picodrive_libretro"]
        case .ps1:                return ["pcsx_rearmed_libretro", "mednafen_psx_libretro"]
        case .pce:                return ["mednafen_pce_fast_libretro", "beetle_pce_fast_libretro"]
        case .chip8:              return ["jaxx_libretro"]
        }
    }

    /// System directory name used for automatic No-Intro / Redump cover artwork lookup.
    public var artworkCollectionName: String? {
        switch self {
        case .nes:     return "Nintendo - Nintendo Entertainment System"
        case .snes:    return "Nintendo - Super Nintendo Entertainment System"
        case .n64:     return "Nintendo - Nintendo 64"
        case .gb:      return "Nintendo - Game Boy"
        case .gbc:     return "Nintendo - Game Boy Color"
        case .gba:     return "Nintendo - Game Boy Advance"
        case .nds:     return "Nintendo - Nintendo DS"
        case .genesis: return "Sega - Mega Drive - Genesis"
        case .ps1:     return "Sony - PlayStation"
        case .sms:     return "Sega - Master System - Mark III"
        case .gg:      return "Sega - Game Gear"
        case .pce:     return "NEC - PC Engine - TurboGrafx 16"
        case .chip8:   return nil
        }
    }

    public var supportsBatterySave: Bool { self != .chip8 }
    public var supportsCheats: Bool { self != .chip8 }
    public var supportsTouchScreen: Bool { self == .nds }
    public var supportsAnalogStick: Bool { self == .n64 || self == .ps1 }

    public var controlProfile: ControlProfile {
        switch self {
        case .nes, .gb, .gbc, .sms, .gg, .pce: return .twoButton
        case .gba:                             return .handheldLR
        case .snes:                            return .fourButtonLR
        case .n64:                             return .n64
        case .nds:                             return .dualScreen
        case .genesis:                         return .segaSixButton
        case .ps1:                             return .playstation
        case .chip8:                           return .chip8Compact
        }
    }

    /// Accent color RGB (0...1) used for cartridge art cards, console skins, and badges.
    public var accentRGB: (Double, Double, Double) {
        switch self {
        case .nes:     return (0.86, 0.22, 0.22)
        case .snes:    return (0.55, 0.42, 0.88)
        case .n64:     return (0.18, 0.68, 0.42)
        case .gb:      return (0.48, 0.64, 0.24)
        case .gbc:     return (0.52, 0.34, 0.90)
        case .gba:     return (0.30, 0.42, 0.94)
        case .nds:     return (0.24, 0.68, 0.92)
        case .genesis: return (0.14, 0.62, 0.88)
        case .ps1:     return (0.28, 0.56, 0.96)
        case .sms:     return (0.84, 0.28, 0.34)
        case .gg:      return (0.20, 0.72, 0.68)
        case .pce:     return (0.94, 0.44, 0.18)
        case .chip8:   return (0.92, 0.64, 0.18)
        }
    }

    /// Detects the console system from file extension and optional ROM header bytes.
    public static func detect(fileExtension: String, headerData: Data? = nil) -> ConsoleSystem? {
        let ext = fileExtension.lowercased()
        if ext == "gb", let data = headerData, data.count > 0x143 {
            let cgbFlag = data[0x143]
            if cgbFlag == 0xC0 || cgbFlag == 0x80 {
                return .gbc
            }
            return .gb
        }
        for system in ConsoleSystem.allCases {
            if system.supportedExtensions.contains(ext) {
                return system
            }
        }
        // Header magic sniffing for extensionless or .bin files
        if let data = headerData {
            if data.count >= 4 {
                if data[0] == 0x4E, data[1] == 0x45, data[2] == 0x53, data[3] == 0x1A {
                    return .nes
                }
                // N64 big-endian (.z64), byte-swapped (.v64), little-endian (.n64)
                if (data[0] == 0x80 && data[1] == 0x37 && data[2] == 0x12 && data[3] == 0x40) ||
                   (data[0] == 0x37 && data[1] == 0x80 && data[2] == 0x40 && data[3] == 0x12) ||
                   (data[0] == 0x40 && data[1] == 0x12 && data[2] == 0x37 && data[3] == 0x80) {
                    return .n64
                }
            }
            if data.count >= 0x110 {
                let slice = data[0x100..<0x104]
                if String(data: slice, encoding: .ascii) == "SEGA" {
                    return .genesis
                }
            }
            if data.count >= 0x7FF8 {
                let tmr = data[0x7FF0..<0x7FF8]
                if String(data: tmr, encoding: .ascii) == "TMR SEGA" {
                    return .sms
                }
            }
        }
        return nil
    }
}
