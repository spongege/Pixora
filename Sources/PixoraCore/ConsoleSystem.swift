import Foundation

/// Button layout profile used by on-screen controls and controller mapping UI.
public enum ControlProfile: String, Codable, Sendable {
    case twoButton        // D-Pad + A, B, Start, Select (NES, GB, GBC)
    case fourButtonLR     // D-Pad + A, B, X, Y, L, R, Start, Select (SNES, PS1)
    case handheldLR       // D-Pad + A, B, L, R, Start, Select (GBA)
    case segaSixButton    // D-Pad + A, B, C, X, Y, Z, Start (Genesis)
    case chip8Compact     // D-Pad + A, B, Start, Select mapped to common CHIP-8 keys
}

/// Supported retro console and handheld systems.
public enum ConsoleSystem: String, CaseIterable, Codable, Identifiable, Sendable, Hashable {
    case nes
    case gb
    case gbc
    case gba
    case snes
    case genesis
    case chip8

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .nes:     return "Nintendo Entertainment System"
        case .gb:      return "Game Boy"
        case .gbc:     return "Game Boy Color"
        case .gba:     return "Game Boy Advance"
        case .snes:    return "Super Nintendo"
        case .genesis: return "Sega Genesis / Mega Drive"
        case .chip8:   return "CHIP-8"
        }
    }

    public var shortName: String {
        switch self {
        case .nes:     return "NES"
        case .gb:      return "GB"
        case .gbc:     return "GBC"
        case .gba:     return "GBA"
        case .snes:    return "SNES"
        case .genesis: return "MD"
        case .chip8:   return "CHIP-8"
        }
    }

    public var manufacturer: String {
        switch self {
        case .nes, .gb, .gbc, .gba, .snes: return "Nintendo"
        case .genesis: return "Sega"
        case .chip8:   return "RCA / Homebrew"
        }
    }

    public var releaseYear: Int {
        switch self {
        case .chip8:   return 1977
        case .nes:     return 1983
        case .genesis: return 1988
        case .gb:      return 1989
        case .snes:    return 1990
        case .gbc:     return 1998
        case .gba:     return 2001
        }
    }

    public var supportedExtensions: [String] {
        switch self {
        case .nes:     return ["nes", "unf", "unif"]
        case .gb:      return ["gb"]
        case .gbc:     return ["gbc", "cgb"]
        case .gba:     return ["gba"]
        case .snes:    return ["sfc", "smc"]
        case .genesis: return ["md", "gen", "smd"]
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
        case .nes:     return 256
        case .gb, .gbc: return 160
        case .gba:     return 240
        case .snes:    return 256
        case .genesis: return 320
        case .chip8:   return 128
        }
    }

    public var nativeHeight: Int {
        switch self {
        case .nes:     return 240
        case .gb, .gbc: return 144
        case .gba:     return 160
        case .snes:    return 224
        case .genesis: return 224
        case .chip8:   return 64
        }
    }

    public var displayAspectRatio: Double {
        switch self {
        case .nes:     return 4.0 / 3.0
        case .gb, .gbc: return 160.0 / 144.0
        case .gba:     return 240.0 / 160.0
        case .snes:    return 4.0 / 3.0
        case .genesis: return 4.0 / 3.0
        case .chip8:   return 2.0
        }
    }

    /// True if Pixora ships a built-in native C99 core with zero external files required.
    public var hasBuiltInCore: Bool {
        switch self {
        case .nes, .gb, .gbc, .chip8: return true
        case .gba, .snes, .genesis:   return false
        }
    }

    /// Candidate Libretro core base names searched in the user's Cores/ directory.
    public var externalCoreCandidates: [String] {
        switch self {
        case .nes:     return ["nestopia_libretro", "fceumm_libretro"]
        case .gb, .gbc: return ["gambatte_libretro", "sameboy_libretro", "mgba_libretro"]
        case .gba:     return ["mgba_libretro", "vba_next_libretro", "gpsp_libretro"]
        case .snes:    return ["snes9x_libretro", "bsnes_libretro"]
        case .genesis: return ["genesis_plus_gx_libretro", "picodrive_libretro"]
        case .chip8:   return ["jaxx_libretro"]
        }
    }

    public var supportsBatterySave: Bool {
        switch self {
        case .chip8: return false
        default:     return true
        }
    }

    public var controlProfile: ControlProfile {
        switch self {
        case .nes, .gb, .gbc: return .twoButton
        case .gba:            return .handheldLR
        case .snes:           return .fourButtonLR
        case .genesis:        return .segaSixButton
        case .chip8:          return .chip8Compact
        }
    }

    /// Accent color RGB (0...1) used for cartridge art cards and badges.
    public var accentRGB: (Double, Double, Double) {
        switch self {
        case .nes:     return (0.86, 0.22, 0.22)
        case .gb:      return (0.48, 0.62, 0.26)
        case .gbc:     return (0.48, 0.34, 0.88)
        case .gba:     return (0.28, 0.44, 0.92)
        case .snes:    return (0.55, 0.42, 0.86)
        case .genesis: return (0.14, 0.62, 0.86)
        case .chip8:   return (0.92, 0.62, 0.16)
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
        // Fallback header magic sniffing for extensionless or .bin files
        if let data = headerData {
            if data.count >= 4,
               data[0] == 0x4E, data[1] == 0x45, data[2] == 0x53, data[3] == 0x1A {
                return .nes
            }
            if data.count >= 0x110 {
                let slice = data[0x100..<0x104]
                if String(data: slice, encoding: .ascii) == "SEGA" {
                    return .genesis
                }
            }
        }
        return nil
    }
}
