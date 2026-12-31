import Foundation
import PixoraCore

/// Physical buttons on standard MFi, PlayStation, Xbox, Backbone, and Nintendo Switch controllers.
public enum HardwareButtonSlot: String, CaseIterable, Codable, Identifiable, Sendable {
    case faceA
    case faceB
    case faceX
    case faceY
    case l1
    case r1
    case l2
    case r2
    case l3
    case r3
    case menu
    case options

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .faceA:   return "Bottom Face (Cross / A)"
        case .faceB:   return "Right Face (Circle / B)"
        case .faceX:   return "Left Face (Square / X)"
        case .faceY:   return "Top Face (Triangle / Y)"
        case .l1:      return "L1 / LB"
        case .r1:      return "R1 / RB"
        case .l2:      return "L2 / LT"
        case .r2:      return "R2 / RT"
        case .l3:      return "L3 (Left Stick Click)"
        case .r3:      return "R3 (Right Stick Click)"
        case .menu:    return "Menu / Plus"
        case .options: return "Options / Minus"
        }
    }
}

/// Customizable mapping from physical hardware controller buttons to logical RetroButtons,
/// with built-in Standard (Xbox/PS) and Nintendo (Swapped A/B & X/Y) presets.
public struct ControllerButtonMapping: Codable, Sendable, Equatable {
    public var slotToButton: [String: Int] // HardwareButtonSlot.rawValue -> RetroButton.rawValue
    public var swapABXY: Bool

    public init(
        slotToButton: [String: Int] = ControllerButtonMapping.standardBindings,
        swapABXY: Bool = false
    ) {
        self.slotToButton = slotToButton
        self.swapABXY = swapABXY
    }

    public static let standardBindings: [String: Int] = [
        HardwareButtonSlot.faceA.rawValue:   RetroButton.b.rawValue,      // Bottom = B / Cross
        HardwareButtonSlot.faceB.rawValue:   RetroButton.a.rawValue,      // Right  = A / Circle
        HardwareButtonSlot.faceX.rawValue:   RetroButton.y.rawValue,      // Left   = Y / Square
        HardwareButtonSlot.faceY.rawValue:   RetroButton.x.rawValue,      // Top    = X / Triangle
        HardwareButtonSlot.l1.rawValue:      RetroButton.l.rawValue,
        HardwareButtonSlot.r1.rawValue:      RetroButton.r.rawValue,
        HardwareButtonSlot.l2.rawValue:      RetroButton.l2.rawValue,
        HardwareButtonSlot.r2.rawValue:      RetroButton.r2.rawValue,
        HardwareButtonSlot.l3.rawValue:      RetroButton.l3.rawValue,
        HardwareButtonSlot.r3.rawValue:      RetroButton.r3.rawValue,
        HardwareButtonSlot.menu.rawValue:    RetroButton.start.rawValue,
        HardwareButtonSlot.options.rawValue: RetroButton.select.rawValue
    ]

    public func retroButton(for slot: HardwareButtonSlot) -> RetroButton {
        let baseRaw = slotToButton[slot.rawValue] ?? Self.standardBindings[slot.rawValue] ?? RetroButton.a.rawValue
        let base = RetroButton(rawValue: baseRaw) ?? .a
        guard swapABXY else { return base }
        switch base {
        case .a: return .b
        case .b: return .a
        case .x: return .y
        case .y: return .x
        default: return base
        }
    }

    public mutating func set(_ button: RetroButton, for slot: HardwareButtonSlot) {
        slotToButton[slot.rawValue] = button.rawValue
    }

    private static let storageKey = "pixora.controllerButtonMapping.v1"

    public static func load(from defaults: UserDefaults = .standard) -> ControllerButtonMapping {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(ControllerButtonMapping.self, from: data) else {
            return ControllerButtonMapping()
        }
        return decoded
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
