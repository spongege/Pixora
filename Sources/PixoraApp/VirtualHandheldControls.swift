#if os(iOS)
import SwiftUI
import UIKit
import PixoraCore
import PixoraInput

/// Authentic per-console visual theme for Pixora's multi-touch iPhone handheld chassis.
private struct ConsoleSkinStyle {
    let deckBackground: UIColor
    let dpadFill: UIColor
    let aColor: UIColor
    let bColor: UIColor
    let xColor: UIColor
    let yColor: UIColor
    let shoulderColor: UIColor
    let pillColor: UIColor
    let labelColor: UIColor
    let speakerDots: Bool

    static func style(
        for system: ConsoleSystem,
        theme: ControllerSkinTheme,
        customSkin: CustomSkinDescriptor?
    ) -> ConsoleSkinStyle {
        if let custom = customSkin {
            return ConsoleSkinStyle(
                deckBackground: uiColor(hex: custom.deckHex, fallback: UIColor(white: 0.10, alpha: 1)),
                dpadFill: uiColor(hex: custom.dpadHex, fallback: UIColor(white: 0.22, alpha: 1)),
                aColor: uiColor(hex: custom.buttonAHex, fallback: UIColor.systemOrange),
                bColor: uiColor(hex: custom.buttonBHex, fallback: UIColor.systemRed),
                xColor: uiColor(hex: custom.accentHex, fallback: UIColor.systemTeal),
                yColor: uiColor(hex: custom.accentHex, fallback: UIColor.systemTeal),
                shoulderColor: uiColor(hex: custom.dpadHex, fallback: UIColor(white: 0.28, alpha: 1)),
                pillColor: uiColor(hex: custom.dpadHex, fallback: UIColor(white: 0.25, alpha: 1)),
                labelColor: UIColor.white.withAlphaComponent(0.85),
                speakerDots: false
            )
        }

        switch theme {
        case .nightAtlas, .relayWorks:
            guard let skin = AtlasSkin.style(for: system, theme: theme) else { return classicStyle(for: system) }
            let base = uiColor(hex: skin.deck, fallback: .darkGray)
            let key = uiColor(hex: skin.key, fallback: .systemMint)
            let light = uiColor(hex: skin.light, fallback: .systemYellow)
            return ConsoleSkinStyle(deckBackground: base, dpadFill: base, aColor: light, bColor: key,
                                    xColor: key, yColor: light, shoulderColor: base, pillColor: base,
                                    labelColor: .white, speakerDots: false)
        case .midnightStealth:
            return ConsoleSkinStyle(
                deckBackground: UIColor(red: 0.05, green: 0.055, blue: 0.07, alpha: 1),
                dpadFill: UIColor(red: 0.14, green: 0.15, blue: 0.19, alpha: 1),
                aColor: UIColor(red: 0.96, green: 0.68, blue: 0.24, alpha: 1),
                bColor: UIColor(red: 0.24, green: 0.26, blue: 0.32, alpha: 1),
                xColor: UIColor(red: 0.20, green: 0.22, blue: 0.28, alpha: 1),
                yColor: UIColor(red: 0.20, green: 0.22, blue: 0.28, alpha: 1),
                shoulderColor: UIColor(red: 0.16, green: 0.18, blue: 0.22, alpha: 1),
                pillColor: UIColor(red: 0.16, green: 0.18, blue: 0.22, alpha: 1),
                labelColor: UIColor.white.withAlphaComponent(0.75),
                speakerDots: false
            )
        case .translucentRetro:
            let (r, g, b) = system.accentRGB
            return ConsoleSkinStyle(
                deckBackground: UIColor(red: r * 0.32, green: g * 0.32, blue: b * 0.42, alpha: 0.92),
                dpadFill: UIColor.white.withAlphaComponent(0.24),
                aColor: UIColor(red: r, green: g, blue: b, alpha: 0.88),
                bColor: UIColor(red: min(1, r + 0.15), green: g * 0.7, blue: b * 0.7, alpha: 0.85),
                xColor: UIColor.white.withAlphaComponent(0.30),
                yColor: UIColor.white.withAlphaComponent(0.30),
                shoulderColor: UIColor.white.withAlphaComponent(0.26),
                pillColor: UIColor.white.withAlphaComponent(0.22),
                labelColor: UIColor.white.withAlphaComponent(0.9),
                speakerDots: true
            )
        case .minimalistGlass:
            return ConsoleSkinStyle(
                deckBackground: UIColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 1),
                dpadFill: UIColor.white.withAlphaComponent(0.16),
                aColor: UIColor.white.withAlphaComponent(0.24),
                bColor: UIColor.white.withAlphaComponent(0.20),
                xColor: UIColor.white.withAlphaComponent(0.18),
                yColor: UIColor.white.withAlphaComponent(0.18),
                shoulderColor: UIColor.white.withAlphaComponent(0.16),
                pillColor: UIColor.white.withAlphaComponent(0.16),
                labelColor: UIColor.white.withAlphaComponent(0.85),
                speakerDots: false
            )
        case .classicHardware:
            return classicStyle(for: system)
        }
    }

    private static func uiColor(hex: String, fallback: UIColor) -> UIColor {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else { return fallback }
        let r = CGFloat((val >> 16) & 0xFF) / 255.0
        let g = CGFloat((val >> 8) & 0xFF) / 255.0
        let b = CGFloat(val & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }

    private static func classicStyle(for system: ConsoleSystem) -> ConsoleSkinStyle {
        switch system {
        case .gb:
            return ConsoleSkinStyle(
                deckBackground: UIColor(red: 0.78, green: 0.77, blue: 0.73, alpha: 1),
                dpadFill: UIColor(red: 0.14, green: 0.14, blue: 0.16, alpha: 1),
                aColor: UIColor(red: 0.56, green: 0.11, blue: 0.28, alpha: 1),
                bColor: UIColor(red: 0.56, green: 0.11, blue: 0.28, alpha: 1),
                xColor: UIColor(white: 0.24, alpha: 1),
                yColor: UIColor(white: 0.24, alpha: 1),
                shoulderColor: UIColor(white: 0.45, alpha: 1),
                pillColor: UIColor(red: 0.42, green: 0.43, blue: 0.47, alpha: 1),
                labelColor: UIColor(red: 0.16, green: 0.18, blue: 0.36, alpha: 0.85),
                speakerDots: true
            )
        case .gbc:
            return ConsoleSkinStyle(
                deckBackground: UIColor(red: 0.24, green: 0.16, blue: 0.48, alpha: 1),
                dpadFill: UIColor(red: 0.13, green: 0.13, blue: 0.16, alpha: 1),
                aColor: UIColor(red: 0.18, green: 0.19, blue: 0.23, alpha: 1),
                bColor: UIColor(red: 0.18, green: 0.19, blue: 0.23, alpha: 1),
                xColor: UIColor(white: 0.25, alpha: 1),
                yColor: UIColor(white: 0.25, alpha: 1),
                shoulderColor: UIColor(white: 0.32, alpha: 1),
                pillColor: UIColor(red: 0.15, green: 0.14, blue: 0.22, alpha: 1),
                labelColor: UIColor.white.withAlphaComponent(0.75),
                speakerDots: true
            )
        case .gba:
            return ConsoleSkinStyle(
                deckBackground: UIColor(red: 0.20, green: 0.24, blue: 0.56, alpha: 1),
                dpadFill: UIColor(red: 0.62, green: 0.64, blue: 0.70, alpha: 1),
                aColor: UIColor(red: 0.64, green: 0.66, blue: 0.72, alpha: 1),
                bColor: UIColor(red: 0.64, green: 0.66, blue: 0.72, alpha: 1),
                xColor: UIColor(white: 0.55, alpha: 1),
                yColor: UIColor(white: 0.55, alpha: 1),
                shoulderColor: UIColor(red: 0.58, green: 0.60, blue: 0.66, alpha: 1),
                pillColor: UIColor(red: 0.52, green: 0.54, blue: 0.60, alpha: 1),
                labelColor: UIColor.white.withAlphaComponent(0.8),
                speakerDots: true
            )
        case .n64:
            // Classic N64 charcoal shell with iconic Blue A, Green B, Yellow C-Buttons, Red Start
            return ConsoleSkinStyle(
                deckBackground: UIColor(red: 0.14, green: 0.15, blue: 0.18, alpha: 1),
                dpadFill: UIColor(red: 0.24, green: 0.25, blue: 0.30, alpha: 1),
                aColor: UIColor(red: 0.14, green: 0.44, blue: 0.90, alpha: 1), // Blue A
                bColor: UIColor(red: 0.16, green: 0.68, blue: 0.34, alpha: 1), // Green B
                xColor: UIColor(red: 0.94, green: 0.76, blue: 0.14, alpha: 1), // Yellow C
                yColor: UIColor(red: 0.94, green: 0.76, blue: 0.14, alpha: 1), // Yellow C
                shoulderColor: UIColor(red: 0.34, green: 0.36, blue: 0.42, alpha: 1),
                pillColor: UIColor(red: 0.86, green: 0.20, blue: 0.20, alpha: 1), // Red Start
                labelColor: UIColor.white.withAlphaComponent(0.8),
                speakerDots: false
            )
        case .nds:
            // Sleek matte obsidian DS Lite handheld chassis
            return ConsoleSkinStyle(
                deckBackground: UIColor(red: 0.10, green: 0.11, blue: 0.14, alpha: 1),
                dpadFill: UIColor(red: 0.22, green: 0.23, blue: 0.27, alpha: 1),
                aColor: UIColor(red: 0.24, green: 0.26, blue: 0.32, alpha: 1),
                bColor: UIColor(red: 0.24, green: 0.26, blue: 0.32, alpha: 1),
                xColor: UIColor(red: 0.24, green: 0.26, blue: 0.32, alpha: 1),
                yColor: UIColor(red: 0.24, green: 0.26, blue: 0.32, alpha: 1),
                shoulderColor: UIColor(red: 0.28, green: 0.30, blue: 0.36, alpha: 1),
                pillColor: UIColor(red: 0.22, green: 0.24, blue: 0.29, alpha: 1),
                labelColor: UIColor.white.withAlphaComponent(0.85),
                speakerDots: true
            )
        case .ps1:
            // Classic PlayStation grey shell with iconic colored face symbols
            return ConsoleSkinStyle(
                deckBackground: UIColor(red: 0.20, green: 0.21, blue: 0.24, alpha: 1),
                dpadFill: UIColor(red: 0.14, green: 0.15, blue: 0.18, alpha: 1),
                aColor: UIColor(red: 0.88, green: 0.28, blue: 0.32, alpha: 1), // Circle (Red)
                bColor: UIColor(red: 0.26, green: 0.54, blue: 0.94, alpha: 1), // Cross (Blue)
                xColor: UIColor(red: 0.20, green: 0.72, blue: 0.54, alpha: 1), // Triangle (Green)
                yColor: UIColor(red: 0.86, green: 0.42, blue: 0.74, alpha: 1), // Square (Pink)
                shoulderColor: UIColor(red: 0.30, green: 0.32, blue: 0.36, alpha: 1),
                pillColor: UIColor(red: 0.28, green: 0.29, blue: 0.33, alpha: 1),
                labelColor: UIColor.white.withAlphaComponent(0.8),
                speakerDots: false
            )
        case .snes:
            return ConsoleSkinStyle(
                deckBackground: UIColor(red: 0.15, green: 0.16, blue: 0.20, alpha: 1),
                dpadFill: UIColor(red: 0.22, green: 0.23, blue: 0.28, alpha: 1),
                aColor: UIColor(red: 0.86, green: 0.22, blue: 0.22, alpha: 1),
                bColor: UIColor(red: 0.90, green: 0.74, blue: 0.16, alpha: 1),
                xColor: UIColor(red: 0.18, green: 0.44, blue: 0.86, alpha: 1),
                yColor: UIColor(red: 0.18, green: 0.66, blue: 0.36, alpha: 1),
                shoulderColor: UIColor(red: 0.36, green: 0.37, blue: 0.43, alpha: 1),
                pillColor: UIColor(red: 0.28, green: 0.29, blue: 0.34, alpha: 1),
                labelColor: UIColor.white.withAlphaComponent(0.75),
                speakerDots: false
            )
        case .nes:
            return ConsoleSkinStyle(
                deckBackground: UIColor(red: 0.12, green: 0.12, blue: 0.14, alpha: 1),
                dpadFill: UIColor(red: 0.22, green: 0.22, blue: 0.25, alpha: 1),
                aColor: UIColor(red: 0.85, green: 0.16, blue: 0.18, alpha: 1),
                bColor: UIColor(red: 0.85, green: 0.16, blue: 0.18, alpha: 1),
                xColor: UIColor(white: 0.28, alpha: 1),
                yColor: UIColor(white: 0.28, alpha: 1),
                shoulderColor: UIColor(white: 0.28, alpha: 1),
                pillColor: UIColor(white: 0.28, alpha: 1),
                labelColor: UIColor(red: 0.88, green: 0.24, blue: 0.24, alpha: 0.9),
                speakerDots: false
            )
        case .genesis:
            return ConsoleSkinStyle(
                deckBackground: UIColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 1),
                dpadFill: UIColor(red: 0.18, green: 0.19, blue: 0.23, alpha: 1),
                aColor: UIColor(red: 0.16, green: 0.52, blue: 0.84, alpha: 1),
                bColor: UIColor(red: 0.16, green: 0.52, blue: 0.84, alpha: 1),
                xColor: UIColor(white: 0.24, alpha: 1),
                yColor: UIColor(white: 0.24, alpha: 1),
                shoulderColor: UIColor(red: 0.14, green: 0.44, blue: 0.72, alpha: 1),
                pillColor: UIColor(white: 0.24, alpha: 1),
                labelColor: UIColor(red: 0.22, green: 0.68, blue: 0.94, alpha: 0.85),
                speakerDots: false
            )
        default:
            let (r, g, b) = system.accentRGB
            return ConsoleSkinStyle(
                deckBackground: UIColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 1),
                dpadFill: UIColor(white: 0.22, alpha: 1),
                aColor: UIColor(red: r, green: g, blue: b, alpha: 1),
                bColor: UIColor(red: 0.80, green: 0.28, blue: 0.30, alpha: 1),
                xColor: UIColor(white: 0.30, alpha: 1),
                yColor: UIColor(white: 0.30, alpha: 1),
                shoulderColor: UIColor(white: 0.28, alpha: 1),
                pillColor: UIColor(white: 0.26, alpha: 1),
                labelColor: UIColor.white.withAlphaComponent(0.75),
                speakerDots: false
            )
        }
    }
}

private struct PadHitZone {
    enum Kind {
        case dpad
        case analogStick
        case button(RetroButton, label: String, color: UIColor)
    }
    let kind: Kind
    let frame: CGRect
    let isPill: Bool

    var id: String {
        switch kind {
        case .analogStick: return "Stick"
        case .dpad: return "D-pad"
        case .button(let button, _, _): return "button-\(button.rawValue)"
        }
    }
}

/// High-responsiveness UIKit multi-touch handheld controller surface supporting all 13 systems:
/// 8-way rolling D-Pad, true continuous 360-degree Analog Thumbstick (N64/PS1), N64 C-buttons & Z trigger,
/// DS Mic button, PS1 L2/R2 + symbol buttons, Sustain rings, and Turbo auto-fire indicators.
struct VirtualHandheldPad: UIViewRepresentable {
    let system: ConsoleSystem
    let skinTheme: ControllerSkinTheme
    let customSkin: CustomSkinDescriptor?
    let customBackgroundImageURL: URL?
    let isLandscapeOverlay: Bool
    let opacity: Double
    let scale: Double
    let hapticsEnabled: Bool
    let sustainedButtons: Set<RetroButton>
    let turboButtons: Set<RetroButton>
    let onStateChanged: (ControllerState) -> Void
    let onAnalogChanged: (AnalogStickState) -> Void

    var placements: [String: TouchPlacement] = [:]
    var editing = false
    var selected: String?
    var select: ((String) -> Void)?
    var move: ((String, TouchPlacement) -> Void)?

    func makeUIView(context: Context) -> HandheldTouchCanvasView {
        let view = HandheldTouchCanvasView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        view.onStateChanged = onStateChanged
        view.onAnalogChanged = onAnalogChanged
        return view
    }

    func updateUIView(_ uiView: HandheldTouchCanvasView, context: Context) {
        let layoutChanged = uiView.system != system || uiView.skinTheme != skinTheme ||
            uiView.customSkin != customSkin || uiView.isLandscapeOverlay != isLandscapeOverlay ||
            uiView.padScale != CGFloat(scale)
        let appearanceChanged = uiView.padOpacity != CGFloat(opacity) || uiView.backgroundURL != customBackgroundImageURL ||
            uiView.sustainedButtons != sustainedButtons || uiView.turboButtons != turboButtons
        let editsChanged = uiView.placements != placements || uiView.selected != selected || uiView.editing != editing
        uiView.placements = placements
        uiView.editing = editing
        uiView.selected = selected
        uiView.select = select
        uiView.move = move
        uiView.system = system
        uiView.skinTheme = skinTheme
        uiView.customSkin = customSkin
        uiView.backgroundURL = customBackgroundImageURL
        uiView.isLandscapeOverlay = isLandscapeOverlay
        uiView.padOpacity = CGFloat(opacity)
        uiView.padScale = CGFloat(scale)
        uiView.hapticsEnabled = hapticsEnabled
        uiView.sustainedButtons = sustainedButtons
        uiView.turboButtons = turboButtons
        uiView.onStateChanged = onStateChanged
        uiView.onAnalogChanged = onAnalogChanged
        if layoutChanged || editsChanged { uiView.setNeedsLayout() }
        if appearanceChanged { uiView.setNeedsDisplay() }
    }
}

final class HandheldTouchCanvasView: UIView {
    var system: ConsoleSystem = .nes
    var skinTheme: ControllerSkinTheme = .classicHardware
    var customSkin: CustomSkinDescriptor?
    private var customBackgroundImage: UIImage?
    var backgroundURL: URL? {
        didSet {
            if oldValue != backgroundURL {
                customBackgroundImage = backgroundURL.flatMap { UIImage(contentsOfFile: $0.path) }
            }
        }
    }
    var isLandscapeOverlay: Bool = false
    var padOpacity: CGFloat = 0.86
    var padScale: CGFloat = 1.0
    var hapticsEnabled: Bool = true
    var sustainedButtons: Set<RetroButton> = []
    var turboButtons: Set<RetroButton> = []
    var onStateChanged: ((ControllerState) -> Void)?
    var onAnalogChanged: ((AnalogStickState) -> Void)?

    var placements: [String: TouchPlacement] = [:]
    var editing = false
    var selected: String?
    var select: ((String) -> Void)?
    var move: ((String, TouchPlacement) -> Void)?
    private var drag: (touch: UITouch, id: String, offset: CGPoint)?
    private var draft: TouchPlacement?

    private var zones: [PadHitZone] = []
    private var touchToState: [UITouch: ControllerState] = [:]
    private var analogTouch: UITouch?
    private var analogNorm: CGPoint = .zero // -1...1 in X and Y
    private var combinedState: ControllerState = []
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        haptic.prepare()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        rebuildZones()
        setNeedsDisplay()
    }

    private func rebuildZones() {
        let w = bounds.width
        let h = bounds.height
        guard w > 40, h > 40 else { zones = []; return }

        let style = ConsoleSkinStyle.style(for: system, theme: skinTheme, customSkin: customSkin)
        let profile = system.controlProfile
        var list: [PadHitZone] = []

        let marginX: CGFloat = isLandscapeOverlay ? 22 : 18
        let baseDpad = min(isLandscapeOverlay ? 142 : 138, min(w * 0.36, h * 0.56))
        let dpadSize: CGFloat = min(baseDpad * padScale, min(w * 0.42, h * 0.66))
        let centerY: CGFloat = isLandscapeOverlay ? (h * 0.62) : (h * 0.50)

        // Shoulder bumpers
        switch profile {
        case .handheldLR, .fourButtonLR, .dualScreen:
            let shW: CGFloat = (isLandscapeOverlay ? 84 : 92) * min(padScale, 1.12)
            let shH: CGFloat = 30
            let shY: CGFloat = isLandscapeOverlay ? 12 : 8
            list.append(PadHitZone(kind: .button(.l, label: "L", color: style.shoulderColor), frame: CGRect(x: marginX, y: shY, width: shW, height: shH), isPill: true))
            list.append(PadHitZone(kind: .button(.r, label: "R", color: style.shoulderColor), frame: CGRect(x: w - marginX - shW, y: shY, width: shW, height: shH), isPill: true))

        case .n64:
            let shW: CGFloat = 76
            let shH: CGFloat = 30
            let shY: CGFloat = isLandscapeOverlay ? 12 : 8
            list.append(PadHitZone(kind: .button(.l, label: "L", color: style.shoulderColor), frame: CGRect(x: marginX, y: shY, width: shW, height: shH), isPill: true))
            list.append(PadHitZone(kind: .button(.l2, label: "Z", color: UIColor(red: 0.42, green: 0.44, blue: 0.52, alpha: 1)), frame: CGRect(x: marginX + shW + 10, y: shY, width: 64, height: shH), isPill: true))
            list.append(PadHitZone(kind: .button(.r, label: "R", color: style.shoulderColor), frame: CGRect(x: w - marginX - shW, y: shY, width: shW, height: shH), isPill: true))

        case .playstation:
            let shW: CGFloat = 68
            let shH: CGFloat = 28
            let shY: CGFloat = isLandscapeOverlay ? 12 : 8
            list.append(PadHitZone(kind: .button(.l, label: "L1", color: style.shoulderColor), frame: CGRect(x: marginX, y: shY, width: shW, height: shH), isPill: true))
            list.append(PadHitZone(kind: .button(.l2, label: "L2", color: style.shoulderColor.withAlphaComponent(0.85)), frame: CGRect(x: marginX + shW + 8, y: shY, width: shW, height: shH), isPill: true))
            list.append(PadHitZone(kind: .button(.r2, label: "R2", color: style.shoulderColor.withAlphaComponent(0.85)), frame: CGRect(x: w - marginX - shW * 2 - 8, y: shY, width: shW, height: shH), isPill: true))
            list.append(PadHitZone(kind: .button(.r, label: "R1", color: style.shoulderColor), frame: CGRect(x: w - marginX - shW, y: shY, width: shW, height: shH), isPill: true))

        default:
            break
        }

        // Left side: Analog Thumbstick (N64) or D-Pad (+ optional small analog on PS1)
        if profile == .n64 {
            let stickRect = CGRect(x: marginX, y: centerY - dpadSize * 0.5, width: dpadSize, height: dpadSize)
            list.append(PadHitZone(kind: .analogStick, frame: stickRect, isPill: false))
        } else {
            let dpadRect = CGRect(x: marginX, y: centerY - dpadSize * 0.5, width: dpadSize, height: dpadSize)
            list.append(PadHitZone(kind: .dpad, frame: dpadRect, isPill: false))
        }

        // Right side face buttons
        let rightCenterX = w - marginX - dpadSize * 0.52

        switch profile {
        case .n64:
            // Blue A + Green B on lower-left of right side, 4 Yellow C-Buttons diamond on upper-right!
            let abSize: CGFloat = min(52 * padScale, dpadSize * 0.39)
            let cSize: CGFloat = min(34 * padScale, dpadSize * 0.26)
            let cCx = rightCenterX + abSize * 0.32
            let cCy = centerY - abSize * 0.52
            let cSpread = cSize * 0.96

            list.append(PadHitZone(kind: .button(.cUp, label: "▲", color: style.xColor), frame: CGRect(x: cCx - cSize/2, y: cCy - cSpread - cSize/2, width: cSize, height: cSize), isPill: false))
            list.append(PadHitZone(kind: .button(.cDown, label: "▼", color: style.xColor), frame: CGRect(x: cCx - cSize/2, y: cCy + cSpread - cSize/2, width: cSize, height: cSize), isPill: false))
            list.append(PadHitZone(kind: .button(.cLeft, label: "◄", color: style.xColor), frame: CGRect(x: cCx - cSpread - cSize/2, y: cCy - cSize/2, width: cSize, height: cSize), isPill: false))
            list.append(PadHitZone(kind: .button(.cRight, label: "►", color: style.xColor), frame: CGRect(x: cCx + cSpread - cSize/2, y: cCy - cSize/2, width: cSize, height: cSize), isPill: false))

            list.append(PadHitZone(kind: .button(.b, label: "B", color: style.bColor), frame: CGRect(x: rightCenterX - abSize * 1.15, y: centerY + abSize * 0.04, width: abSize, height: abSize), isPill: false))
            list.append(PadHitZone(kind: .button(.a, label: "A", color: style.aColor), frame: CGRect(x: rightCenterX - abSize * 0.20, y: centerY + abSize * 0.26, width: abSize, height: abSize), isPill: false))

        case .segaSixButton:
            let bs: CGFloat = min(46 * padScale, dpadSize * 0.34)
            let dx = bs * 1.08
            let topY = centerY - bs * 1.02
            let botY = centerY + bs * 0.08
            list.append(PadHitZone(kind: .button(.y, label: "X", color: style.yColor), frame: CGRect(x: rightCenterX - dx - bs/2, y: topY + 6, width: bs, height: bs), isPill: false))
            list.append(PadHitZone(kind: .button(.x, label: "Y", color: style.xColor), frame: CGRect(x: rightCenterX - bs/2, y: topY, width: bs, height: bs), isPill: false))
            list.append(PadHitZone(kind: .button(.l, label: "Z", color: style.xColor), frame: CGRect(x: rightCenterX + dx - bs/2, y: topY - 4, width: bs, height: bs), isPill: false))
            list.append(PadHitZone(kind: .button(.b, label: "A", color: style.bColor), frame: CGRect(x: rightCenterX - dx - bs/2, y: botY + 8, width: bs, height: bs), isPill: false))
            list.append(PadHitZone(kind: .button(.a, label: "B", color: style.aColor), frame: CGRect(x: rightCenterX - bs/2, y: botY, width: bs, height: bs), isPill: false))
            list.append(PadHitZone(kind: .button(.r, label: "C", color: style.shoulderColor), frame: CGRect(x: rightCenterX + dx - bs/2, y: botY - 6, width: bs, height: bs), isPill: false))

        case .fourButtonLR, .dualScreen, .playstation:
            let bs: CGFloat = min(50 * padScale, dpadSize * 0.38)
            let spread = bs * 0.84
            let (lblA, lblB, lblX, lblY) = (profile == .playstation) ? ("○", "×", "△", "□") : ("A", "B", "X", "Y")
            list.append(PadHitZone(kind: .button(.a, label: lblA, color: style.aColor), frame: CGRect(x: rightCenterX + spread - bs/2, y: centerY - bs/2, width: bs, height: bs), isPill: false))
            list.append(PadHitZone(kind: .button(.b, label: lblB, color: style.bColor), frame: CGRect(x: rightCenterX - bs/2, y: centerY + spread - bs/2, width: bs, height: bs), isPill: false))
            list.append(PadHitZone(kind: .button(.x, label: lblX, color: style.xColor), frame: CGRect(x: rightCenterX - bs/2, y: centerY - spread - bs/2, width: bs, height: bs), isPill: false))
            list.append(PadHitZone(kind: .button(.y, label: lblY, color: style.yColor), frame: CGRect(x: rightCenterX - spread - bs/2, y: centerY - bs/2, width: bs, height: bs), isPill: false))

        case .twoButton, .handheldLR, .chip8Compact:
            let bs: CGFloat = min(64 * padScale, dpadSize * 0.46)
            let aLabel = (system == .sms || system == .gg) ? "2" : (system == .pce ? "I" : "A")
            let bLabel = (system == .sms || system == .gg) ? "1" : (system == .pce ? "II" : "B")
            list.append(PadHitZone(kind: .button(.b, label: bLabel, color: style.bColor), frame: CGRect(x: rightCenterX - bs * 0.94, y: centerY + bs * 0.04, width: bs, height: bs), isPill: false))
            list.append(PadHitZone(kind: .button(.a, label: aLabel, color: style.aColor), frame: CGRect(x: rightCenterX + bs * 0.08, y: centerY - bs * 0.62, width: bs, height: bs), isPill: false))
        }

        // Bottom center pills (Start / Select / DS Mic)
        let pillW: CGFloat = 64
        let pillH: CGFloat = 24
        let pillY: CGFloat = h - pillH - (isLandscapeOverlay ? 12 : 16)

        if profile == .n64 {
            list.append(PadHitZone(kind: .button(.start, label: "START", color: style.pillColor), frame: CGRect(x: w * 0.5 - 38, y: pillY, width: 76, height: pillH + 2), isPill: true))
        } else if profile == .dualScreen {
            list.append(PadHitZone(kind: .button(.select, label: "SELECT", color: style.pillColor), frame: CGRect(x: w * 0.5 - pillW - 34, y: pillY, width: pillW, height: pillH), isPill: true))
            list.append(PadHitZone(kind: .button(.l2, label: "MIC", color: UIColor(red: 0.20, green: 0.56, blue: 0.78, alpha: 1)), frame: CGRect(x: w * 0.5 - 24, y: pillY, width: 48, height: pillH), isPill: true))
            list.append(PadHitZone(kind: .button(.start, label: "START", color: style.pillColor), frame: CGRect(x: w * 0.5 + 34, y: pillY, width: pillW, height: pillH), isPill: true))
        } else {
            let selectLabel = (system == .genesis) ? "MODE" : "SELECT"
            let startLabel  = (system == .pce) ? "RUN" : "START"
            list.append(PadHitZone(kind: .button(.select, label: selectLabel, color: style.pillColor), frame: CGRect(x: w * 0.5 - pillW - 10, y: pillY, width: pillW, height: pillH), isPill: true))
            list.append(PadHitZone(kind: .button(.start, label: startLabel, color: style.pillColor), frame: CGRect(x: w * 0.5 + 10, y: pillY, width: pillW, height: pillH), isPill: true))
        }

        self.zones = list.map { zone in
            guard let position = (drag?.id == zone.id ? draft : nil) ?? placements[zone.id] else { return zone }
            return PadHitZone(kind: zone.kind, frame: position.frame(default: zone.frame, in: bounds), isPill: zone.isPill)
        }
    }

    // MARK: - Multi-Touch Hit Testing (Digital + Continuous Analog)

    /// In landscape overlay mode, pass touches outside control zones straight through to the game screen
    /// (enables direct Nintendo DS touch-screen interaction in landscape alongside virtual buttons).
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard isLandscapeOverlay else { return super.point(inside: point, with: event) }
        return zones.contains { $0.frame.insetBy(dx: -14, dy: -14).contains(point) }
    }

    private func analogZone() -> CGRect? {
        for z in zones {
            if case .analogStick = z.kind { return z.frame }
        }
        return nil
    }

    func digitalState(at point: CGPoint) -> ControllerState {
        var result: ControllerState = []
        for zone in zones {
            let expanded = zone.frame.insetBy(dx: -10, dy: -10)
            guard expanded.contains(point) else { continue }
            switch zone.kind {
            case .analogStick:
                break
            case .button(let btn, _, _):
                result.insert(ControllerState(rawValue: btn.bitMask))
            case .dpad:
                let f = zone.frame
                let thirdW = f.width / 3.0
                let thirdH = f.height / 3.0
                if point.y < f.minY + thirdH { result.insert(.up) }
                if point.y > f.maxY - thirdH { result.insert(.down) }
                if point.x < f.minX + thirdW { result.insert(.left) }
                if point.x > f.maxX - thirdW { result.insert(.right) }
            }
        }
        return result
    }

    private func updateAnalogStick(for touch: UITouch) {
        guard let rect = analogZone() else { return }
        let pt = touch.location(in: self)
        let radius = max(1.0, rect.width * 0.45)
        var dx = (pt.x - rect.midX) / radius
        var dy = (pt.y - rect.midY) / radius
        let mag = hypot(dx, dy)
        if mag > 1.0 {
            dx /= mag
            dy /= mag
        }
        analogNorm = CGPoint(x: dx, y: dy)
        let lx = Int16(max(-1.0, min(1.0, dx)) * 32767.0)
        let ly = Int16(max(-1.0, min(1.0, dy)) * 32767.0)
        onAnalogChanged?(AnalogStickState(lx: lx, ly: ly, rx: 0, ry: 0))
        setNeedsDisplay()
    }

    private func recomputeCombinedState() {
        var next: ControllerState = []
        for st in touchToState.values { next.formUnion(st) }
        let newlyPressed = next.subtracting(combinedState)
        if next != combinedState {
            combinedState = next
            if !newlyPressed.isEmpty && hapticsEnabled {
                haptic.impactOccurred()
            }
            onStateChanged?(next)
            setNeedsDisplay()
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if editing {
            guard drag == nil, let touch = touches.first else { return }
            let point = touch.location(in: self)
            guard let zone = zones.reversed().first(where: { $0.frame.contains(point) }) else { return }
            drag = (touch, zone.id, CGPoint(x: point.x - zone.frame.midX, y: point.y - zone.frame.midY))
            draft = nil
            select?(zone.id)
            return
        }
        let aRect = analogZone()?.insetBy(dx: -14, dy: -14)
        for touch in touches {
            let pt = touch.location(in: self)
            if analogTouch == nil, let aRect, aRect.contains(pt) {
                analogTouch = touch
                if hapticsEnabled { haptic.impactOccurred() }
                updateAnalogStick(for: touch)
            } else {
                touchToState[touch] = digitalState(at: pt)
            }
        }
        recomputeCombinedState()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if editing {
            guard let drag, touches.contains(drag.touch), bounds.width > 0, bounds.height > 0 else { return }
            let p = drag.touch.location(in: self)
            var position = placements[drag.id] ?? TouchPlacement()
            position.x = min(1, max(0, Double((p.x - drag.offset.x) / bounds.width)))
            position.y = min(1, max(0, Double((p.y - drag.offset.y) / bounds.height)))
            draft = position
            rebuildZones()
            setNeedsDisplay()
            return
        }
        for touch in touches {
            if touch === analogTouch {
                updateAnalogStick(for: touch)
            } else {
                touchToState[touch] = digitalState(at: touch.location(in: self))
            }
        }
        recomputeCombinedState()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if editing {
            if let drag, touches.contains(drag.touch) {
                if let draft { placements[drag.id] = draft; move?(drag.id, draft) }
                self.drag = nil
                draft = nil
            }
            return
        }
        for touch in touches {
            if touch === analogTouch {
                analogTouch = nil
                analogNorm = .zero
                onAnalogChanged?(.zero)
                setNeedsDisplay()
            } else {
                touchToState.removeValue(forKey: touch)
            }
        }
        recomputeCombinedState()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if editing {
            if let drag, touches.contains(drag.touch) { self.drag = nil; draft = nil; setNeedsLayout() }
        } else { touchesEnded(touches, with: event) }
    }

    // MARK: - Authentic Retro Handheld Chassis Rendering

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let style = ConsoleSkinStyle.style(for: system, theme: skinTheme, customSkin: customSkin)

        ctx.saveGState()
        let atlas = customSkin == nil ? AtlasImages.image(for: system, theme: skinTheme) : nil
        if isLandscapeOverlay, let atlas {
            let depth = min(bounds.width * 0.17, 128)
            ctx.saveGState()
            let panels = UIBezierPath(roundedRect: CGRect(x: -18, y: bounds.height * 0.27, width: depth + 18, height: bounds.height * 0.62), cornerRadius: 28)
            panels.append(UIBezierPath(roundedRect: CGRect(x: bounds.width - depth, y: bounds.height * 0.27, width: depth + 18, height: bounds.height * 0.62), cornerRadius: 28))
            panels.addClip()
            ctx.interpolationQuality = .none
            atlas.draw(in: bounds, blendMode: .normal, alpha: padOpacity * 0.55)
            ctx.restoreGState()
        }
        if !isLandscapeOverlay {
            if let atlas {
                ctx.interpolationQuality = .none
                let scale = max(bounds.width / atlas.size.width, bounds.height / atlas.size.height)
                let size = CGSize(width: atlas.size.width * scale, height: atlas.size.height * scale)
                atlas.draw(in: CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height))
                ctx.setFillColor(UIColor.black.withAlphaComponent(0.19).cgColor)
                ctx.fill(bounds)
            } else if let bg = customBackgroundImage {
                bg.draw(in: rect)
            } else {
                ctx.setFillColor(style.deckBackground.cgColor)
                ctx.fill(rect)
            }
            if style.speakerDots {
                drawSpeakerGrille(in: rect, color: style.labelColor.withAlphaComponent(0.22), ctx: ctx)
            }
        }

        ctx.setAlpha(isLandscapeOverlay ? padOpacity : max(padOpacity, 0.86))

        for zone in zones {
            switch zone.kind {
            case .dpad:
                drawDPad(in: zone.frame, fill: style.dpadFill, ctx: ctx)
            case .analogStick:
                drawAnalogStick(in: zone.frame, ctx: ctx)
            case .button(let btn, let label, let color):
                let pressed = combinedState.contains(ControllerState(rawValue: btn.bitMask))
                drawButton(
                    in: zone.frame,
                    label: label,
                    baseColor: color,
                    isPill: zone.isPill,
                    pressed: pressed,
                    isSustained: sustainedButtons.contains(btn),
                    isTurbo: turboButtons.contains(btn),
                    ctx: ctx
                )
            }
        }
        if editing, let zone = zones.first(where: { $0.id == selected }) {
            ctx.setAlpha(1)
            UIColor.white.setStroke()
            let outline = UIBezierPath(roundedRect: zone.frame.insetBy(dx: -2, dy: -2), cornerRadius: 8)
            outline.lineWidth = 2
            outline.stroke()
        }
        ctx.restoreGState()
    }

    private func drawAnalogStick(in frame: CGRect, ctx: CGContext) {
        // Octagonal-inspired recessed N64 gate + floating thumbstick cap
        ctx.setFillColor(UIColor.black.withAlphaComponent(0.42).cgColor)
        ctx.fillEllipse(in: frame)
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.20).cgColor)
        ctx.setLineWidth(2.0)
        ctx.strokeEllipse(in: frame.insetBy(dx: 2, dy: 2))

        let capSize = frame.width * 0.46
        let travel = frame.width * 0.28
        let cx = frame.midX + analogNorm.x * travel
        let cy = frame.midY + analogNorm.y * travel
        let capRect = CGRect(x: cx - capSize / 2, y: cy - capSize / 2, width: capSize, height: capSize)

        ctx.setFillColor(UIColor(white: 0.72, alpha: 0.95).cgColor)
        ctx.fillEllipse(in: capRect)
        ctx.setFillColor(UIColor(white: 0.52, alpha: 0.9).cgColor)
        ctx.fillEllipse(in: capRect.insetBy(dx: capSize * 0.22, dy: capSize * 0.22))
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.55).cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: capRect)
    }

    private func drawSpeakerGrille(in rect: CGRect, color: UIColor, ctx: CGContext) {
        ctx.setFillColor(color.cgColor)
        let startX = rect.width - 74
        let startY = rect.height - 48
        for row in 0..<3 {
            for col in 0..<5 {
                let dot = CGRect(x: startX + CGFloat(col) * 11, y: startY + CGFloat(row) * 9, width: 4, height: 4)
                ctx.fillEllipse(in: dot)
            }
        }
    }

    private func drawDPad(in frame: CGRect, fill: UIColor, ctx: CGContext) {
        let arm = frame.width * 0.34
        let cx = frame.midX
        let cy = frame.midY

        ctx.setFillColor(UIColor.black.withAlphaComponent(0.28).cgColor)
        ctx.fillEllipse(in: frame.insetBy(dx: -5, dy: -5))

        let vBar = CGRect(x: cx - arm / 2, y: frame.minY, width: arm, height: frame.height)
        let hBar = CGRect(x: frame.minX, y: cy - arm / 2, width: frame.width, height: arm)
        let crossPath = UIBezierPath(roundedRect: vBar, cornerRadius: 8)
        crossPath.append(UIBezierPath(roundedRect: hBar, cornerRadius: 8))

        ctx.setFillColor(fill.cgColor)
        ctx.addPath(crossPath.cgPath)
        ctx.fillPath()

        let highlight = UIColor(red: 0.96, green: 0.68, blue: 0.24, alpha: 0.80).cgColor
        ctx.setFillColor(highlight)
        if combinedState.contains(.up)    { ctx.fill(CGRect(x: cx - arm/2 + 4, y: frame.minY + 4, width: arm - 8, height: arm - 6)) }
        if combinedState.contains(.down)  { ctx.fill(CGRect(x: cx - arm/2 + 4, y: frame.maxY - arm + 2, width: arm - 8, height: arm - 6)) }
        if combinedState.contains(.left)  { ctx.fill(CGRect(x: frame.minX + 4, y: cy - arm/2 + 4, width: arm - 6, height: arm - 8)) }
        if combinedState.contains(.right) { ctx.fill(CGRect(x: frame.maxX - arm + 2, y: cy - arm/2 + 4, width: arm - 6, height: arm - 8)) }

        let dimple = CGRect(x: cx - arm * 0.24, y: cy - arm * 0.24, width: arm * 0.48, height: arm * 0.48)
        ctx.setFillColor(UIColor.black.withAlphaComponent(0.32).cgColor)
        ctx.fillEllipse(in: dimple)
    }

    private func drawButton(
        in frame: CGRect,
        label: String,
        baseColor: UIColor,
        isPill: Bool,
        pressed: Bool,
        isSustained: Bool,
        isTurbo: Bool,
        ctx: CGContext
    ) {
        let drawRect = pressed ? frame.insetBy(dx: 2, dy: 2) : frame
        let path = isPill
            ? UIBezierPath(roundedRect: drawRect, cornerRadius: drawRect.height / 2)
            : UIBezierPath(ovalIn: drawRect)

        if !pressed {
            let shadowRect = drawRect.offsetBy(dx: 0, dy: 3)
            let shadowPath = isPill
                ? UIBezierPath(roundedRect: shadowRect, cornerRadius: shadowRect.height / 2)
                : UIBezierPath(ovalIn: shadowRect)
            ctx.setFillColor(UIColor.black.withAlphaComponent(0.35).cgColor)
            ctx.addPath(shadowPath.cgPath)
            ctx.fillPath()
        }

        ctx.setFillColor((pressed ? baseColor.withAlphaComponent(1.0) : baseColor.withAlphaComponent(0.92)).cgColor)
        ctx.addPath(path.cgPath)
        ctx.fillPath()

        let strokeColor: UIColor
        let lineWidth: CGFloat
        if isTurbo {
            strokeColor = UIColor(red: 0.28, green: 0.86, blue: 0.64, alpha: 1.0)
            lineWidth = 3.0
        } else if isSustained {
            strokeColor = UIColor(red: 0.98, green: 0.72, blue: 0.24, alpha: 1.0)
            lineWidth = 3.0
        } else {
            strokeColor = UIColor.white.withAlphaComponent(pressed ? 0.7 : 0.25)
            lineWidth = pressed ? 2.0 : 1.2
        }

        ctx.setStrokeColor(strokeColor.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.addPath(path.cgPath)
        ctx.strokePath()

        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        let hasRGB = baseColor.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let brightness = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        let ink: UIColor = hasRGB && brightness > 0.56 ? UIColor(white: 0.10, alpha: 1) : .white
        let fontSize: CGFloat = isPill ? 10 : (frame.width < 38 ? 13 : (frame.width < 52 ? 16 : 18))
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .black),
            .foregroundColor: ink
        ]
        let text = NSString(string: label)
        let size = text.size(withAttributes: attrs)
        let textRect = CGRect(
            x: drawRect.midX - size.width / 2,
            y: drawRect.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        text.draw(in: textRect, withAttributes: attrs)
    }
}
#endif
