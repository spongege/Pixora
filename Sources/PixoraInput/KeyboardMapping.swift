import Foundation
import PixoraCore

/// Logical keyboard actions supported during gameplay on macOS (and iOS with hardware keyboards).
public enum KeyboardAction: Equatable, Sendable {
    case button(RetroButton)
    case fastForward
    case rewind
    case quickSave
    case quickLoad
    case pauseMenu
}

/// Hardware-keyCode keyboard mapping with UserDefaults persistence for macOS gameplay.
public struct KeyboardMapping: Codable, Sendable, Equatable {
    public var buttonToKeyCode: [Int: UInt16] // RetroButton.rawValue -> macOS virtual keyCode

    public init(buttonToKeyCode: [Int: UInt16] = KeyboardMapping.defaultBindings) {
        self.buttonToKeyCode = buttonToKeyCode
    }

    /// Standard Apple virtual key codes (ANSI layout-independent)
    public static let defaultBindings: [Int: UInt16] = [
        RetroButton.up.rawValue:     126, // Up Arrow
        RetroButton.down.rawValue:   125, // Down Arrow
        RetroButton.left.rawValue:   123, // Left Arrow
        RetroButton.right.rawValue:  124, // Right Arrow
        RetroButton.a.rawValue:      7,   // X
        RetroButton.b.rawValue:      6,   // Z
        RetroButton.x.rawValue:      1,   // S
        RetroButton.y.rawValue:      0,   // A
        RetroButton.l.rawValue:      12,  // Q
        RetroButton.r.rawValue:      14,  // E
        RetroButton.l2.rawValue:     8,   // C (N64 Z / PS1 L2)
        RetroButton.r2.rawValue:     9,   // V (PS1 R2 / DS Mic)
        RetroButton.start.rawValue:  36,  // Return
        RetroButton.select.rawValue: 51,  // Delete / Backspace
        RetroButton.cUp.rawValue:    34,  // I (N64 C-Up)
        RetroButton.cDown.rawValue:  40,  // K (N64 C-Down)
        RetroButton.cLeft.rawValue:  38,  // J (N64 C-Left)
        RetroButton.cRight.rawValue: 37   // L (N64 C-Right)
    ]

    /// Secondary alternate keys (none conflicting with N64 C-buttons).
    private static let alternateBindings: [UInt16: RetroButton] = [:]

    public func keyCode(for button: RetroButton) -> UInt16 {
        buttonToKeyCode[button.rawValue] ?? Self.defaultBindings[button.rawValue] ?? 0
    }

    public mutating func setKeyCode(_ code: UInt16, for button: RetroButton) {
        buttonToKeyCode[button.rawValue] = code
    }

    public func action(forKeyCode code: UInt16) -> KeyboardAction? {
        for button in RetroButton.allCases {
            if keyCode(for: button) == code {
                return .button(button)
            }
        }
        // Convenience utility hotkeys
        switch code {
        case 49: return .fastForward // Space
        case 48: return .rewind      // Tab
        case 96: return .quickSave   // F5
        case 100: return .quickLoad  // F8
        case 53: return .pauseMenu   // Escape
        default: break
        }
        if let alt = Self.alternateBindings[code] {
            return .button(alt)
        }
        return nil
    }

    public static func label(forKeyCode code: UInt16) -> String {
        switch code {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 34: return "I"
        case 36: return "Return"
        case 37: return "L"
        case 38: return "J"
        case 40: return "K"
        case 48: return "Tab"
        case 49: return "Space"
        case 51: return "Backspace"
        case 53: return "Esc"
        case 56, 60: return "Shift"
        case 96: return "F5"
        case 100: return "F8"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default: return "Key \(code)"
        }
    }

    // MARK: - Persistence

    private static let storageKey = "pixora.keyboardMapping.v1"

    public static func load(from defaults: UserDefaults = .standard) -> KeyboardMapping {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(KeyboardMapping.self, from: data) else {
            return KeyboardMapping()
        }
        return decoded
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
