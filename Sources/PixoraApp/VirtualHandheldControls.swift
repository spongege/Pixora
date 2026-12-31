#if os(iOS)
import SwiftUI
import UIKit
import PixoraCore
import PixoraInput

/// Defines hit zones inside the multi-touch handheld controller surface.
private struct PadHitZone {
    enum Kind {
        case dpad
        case button(RetroButton, label: String, color: UIColor)
    }
    let kind: Kind
    let frame: CGRect
    let isPill: Bool
}

/// High-responsiveness UIKit multi-touch handheld controller surface.
/// Tracks simultaneous touches across D-Pad (with smooth 8-way rolling diagonals) and all face/shoulder buttons.
struct VirtualHandheldPad: UIViewRepresentable {
    let profile: ControlProfile
    let isLandscapeOverlay: Bool
    let opacity: Double
    let hapticsEnabled: Bool
    let accentColor: Color
    let onStateChanged: (ControllerState) -> Void

    func makeUIView(context: Context) -> HandheldTouchCanvasView {
        let view = HandheldTouchCanvasView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        view.onStateChanged = onStateChanged
        return view
    }

    func updateUIView(_ uiView: HandheldTouchCanvasView, context: Context) {
        uiView.profile = profile
        uiView.isLandscapeOverlay = isLandscapeOverlay
        uiView.padOpacity = CGFloat(opacity)
        uiView.hapticsEnabled = hapticsEnabled
        uiView.accentUIColor = UIColor(accentColor)
        uiView.setNeedsLayout()
        uiView.setNeedsDisplay()
    }
}

final class HandheldTouchCanvasView: UIView {
    var profile: ControlProfile = .twoButton
    var isLandscapeOverlay: Bool = false
    var padOpacity: CGFloat = 0.85
    var hapticsEnabled: Bool = true
    var accentUIColor: UIColor = UIColor(red: 0.96, green: 0.68, blue: 0.24, alpha: 1.0)
    var onStateChanged: ((ControllerState) -> Void)?

    private var zones: [PadHitZone] = []
    private var touchToState: [UITouch: ControllerState] = [:]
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

        var list: [PadHitZone] = []
        let hasLR = (profile == .handheldLR || profile == .fourButtonLR || profile == .segaSixButton)
        let hasXY = (profile == .fourButtonLR || profile == .segaSixButton)

        let marginX: CGFloat = isLandscapeOverlay ? 22 : 20
        let dpadSize: CGFloat = min(isLandscapeOverlay ? 148 : 144, min(w * 0.38, h * 0.56))
        let btnSize: CGFloat = hasXY ? min(54, dpadSize * 0.38) : min(64, dpadSize * 0.45)

        // Shoulder buttons L & R along top edge when system uses them
        if hasLR {
            let shW: CGFloat = isLandscapeOverlay ? 88 : 96
            let shH: CGFloat = 34
            let shY: CGFloat = isLandscapeOverlay ? 14 : 8
            list.append(PadHitZone(
                kind: .button(.l, label: "L", color: UIColor(white: 0.28, alpha: 1)),
                frame: CGRect(x: marginX, y: shY, width: shW, height: shH),
                isPill: true
            ))
            list.append(PadHitZone(
                kind: .button(.r, label: "R", color: UIColor(white: 0.28, alpha: 1)),
                frame: CGRect(x: w - marginX - shW, y: shY, width: shW, height: shH),
                isPill: true
            ))
        }

        // D-Pad on left
        let centerY: CGFloat = isLandscapeOverlay ? (h * 0.62) : (h * 0.47)
        let dpadRect = CGRect(
            x: marginX,
            y: centerY - dpadSize * 0.5,
            width: dpadSize,
            height: dpadSize
        )
        list.append(PadHitZone(kind: .dpad, frame: dpadRect, isPill: false))

        // Face buttons on right
        let rightCenterX = w - marginX - dpadSize * 0.5
        if hasXY {
            let spread = btnSize * 0.82
            let aCol = accentUIColor
            let bCol = UIColor(red: 0.82, green: 0.28, blue: 0.32, alpha: 1)
            let xyCol = UIColor(white: 0.32, alpha: 1)

            list.append(PadHitZone(
                kind: .button(.a, label: "A", color: aCol),
                frame: CGRect(x: rightCenterX + spread - btnSize / 2, y: centerY - btnSize / 2, width: btnSize, height: btnSize),
                isPill: false
            ))
            list.append(PadHitZone(
                kind: .button(.b, label: "B", color: bCol),
                frame: CGRect(x: rightCenterX - btnSize / 2, y: centerY + spread - btnSize / 2, width: btnSize, height: btnSize),
                isPill: false
            ))
            list.append(PadHitZone(
                kind: .button(.x, label: "X", color: xyCol),
                frame: CGRect(x: rightCenterX - btnSize / 2, y: centerY - spread - btnSize / 2, width: btnSize, height: btnSize),
                isPill: false
            ))
            list.append(PadHitZone(
                kind: .button(.y, label: "Y", color: xyCol),
                frame: CGRect(x: rightCenterX - spread - btnSize / 2, y: centerY - btnSize / 2, width: btnSize, height: btnSize),
                isPill: false
            ))
        } else {
            let aCol = accentUIColor
            let bCol = UIColor(red: 0.82, green: 0.26, blue: 0.30, alpha: 1)
            list.append(PadHitZone(
                kind: .button(.b, label: "B", color: bCol),
                frame: CGRect(x: rightCenterX - btnSize * 0.92, y: centerY + btnSize * 0.06, width: btnSize, height: btnSize),
                isPill: false
            ))
            list.append(PadHitZone(
                kind: .button(.a, label: "A", color: aCol),
                frame: CGRect(x: rightCenterX + btnSize * 0.06, y: centerY - btnSize * 0.62, width: btnSize, height: btnSize),
                isPill: false
            ))
        }

        // Select & Start pills near bottom center
        let pillW: CGFloat = 68
        let pillH: CGFloat = 26
        let pillY: CGFloat = h - pillH - (isLandscapeOverlay ? 14 : 18)
        list.append(PadHitZone(
            kind: .button(.select, label: "SELECT", color: UIColor(white: 0.26, alpha: 1)),
            frame: CGRect(x: w * 0.5 - pillW - 10, y: pillY, width: pillW, height: pillH),
            isPill: true
        ))
        list.append(PadHitZone(
            kind: .button(.start, label: "START", color: UIColor(white: 0.26, alpha: 1)),
            frame: CGRect(x: w * 0.5 + 10, y: pillY, width: pillW, height: pillH),
            isPill: true
        ))

        self.zones = list
    }

    // MARK: - Multi-Touch Hit Testing

    private func state(at point: CGPoint) -> ControllerState {
        var result: ControllerState = []
        for zone in zones {
            let expanded = zone.frame.insetBy(dx: -10, dy: -10)
            guard expanded.contains(point) else { continue }

            switch zone.kind {
            case .button(let btn, _, _):
                result.insert(ControllerState(rawValue: btn.bitMask))

            case .dpad:
                // 3x3 D-Pad directional zone grid supporting smooth rolling diagonals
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

    private func recomputeCombinedState() {
        var next: ControllerState = []
        for st in touchToState.values {
            next.formUnion(st)
        }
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
        for touch in touches {
            touchToState[touch] = state(at: touch.location(in: self))
        }
        recomputeCombinedState()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            touchToState[touch] = state(at: touch.location(in: self))
        }
        recomputeCombinedState()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            touchToState.removeValue(forKey: touch)
        }
        recomputeCombinedState()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchesEnded(touches, with: event)
    }

    // MARK: - Tactile Retro Handheld Rendering

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.saveGState()
        ctx.setAlpha(padOpacity)

        for zone in zones {
            switch zone.kind {
            case .dpad:
                drawDPad(in: zone.frame, ctx: ctx)
            case .button(let btn, let label, let color):
                let pressed = combinedState.contains(ControllerState(rawValue: btn.bitMask))
                drawButton(in: zone.frame, label: label, baseColor: color, isPill: zone.isPill, pressed: pressed, ctx: ctx)
            }
        }

        ctx.restoreGState()
    }

    private func drawDPad(in frame: CGRect, ctx: CGContext) {
        let arm = frame.width * 0.34
        let cx = frame.midX
        let cy = frame.midY

        // Subtle circular recess behind cross
        ctx.setFillColor(UIColor(white: 0.08, alpha: 0.55).cgColor)
        ctx.fillEllipse(in: frame.insetBy(dx: -4, dy: -4))

        let vBar = CGRect(x: cx - arm / 2, y: frame.minY, width: arm, height: frame.height)
        let hBar = CGRect(x: frame.minX, y: cy - arm / 2, width: frame.width, height: arm)

        let crossPath = UIBezierPath(roundedRect: vBar, cornerRadius: 8)
        crossPath.append(UIBezierPath(roundedRect: hBar, cornerRadius: 8))

        ctx.setFillColor(UIColor(white: 0.22, alpha: 0.95).cgColor)
        ctx.addPath(crossPath.cgPath)
        ctx.fillPath()

        // Active directional highlight
        let highlight = accentUIColor.withAlphaComponent(0.75).cgColor
        ctx.setFillColor(highlight)
        if combinedState.contains(.up) {
            ctx.fill(CGRect(x: cx - arm / 2 + 4, y: frame.minY + 4, width: arm - 8, height: arm - 6))
        }
        if combinedState.contains(.down) {
            ctx.fill(CGRect(x: cx - arm / 2 + 4, y: frame.maxY - arm + 2, width: arm - 8, height: arm - 6))
        }
        if combinedState.contains(.left) {
            ctx.fill(CGRect(x: frame.minX + 4, y: cy - arm / 2 + 4, width: arm - 6, height: arm - 8))
        }
        if combinedState.contains(.right) {
            ctx.fill(CGRect(x: frame.maxX - arm + 2, y: cy - arm / 2 + 4, width: arm - 6, height: arm - 8))
        }

        // Center thumb dimple
        let dimple = CGRect(x: cx - arm * 0.24, y: cy - arm * 0.24, width: arm * 0.48, height: arm * 0.48)
        ctx.setFillColor(UIColor(white: 0.14, alpha: 0.9).cgColor)
        ctx.fillEllipse(in: dimple)
    }

    private func drawButton(
        in frame: CGRect,
        label: String,
        baseColor: UIColor,
        isPill: Bool,
        pressed: Bool,
        ctx: CGContext
    ) {
        let drawRect = pressed ? frame.insetBy(dx: 2, dy: 2) : frame
        let path = isPill
            ? UIBezierPath(roundedRect: drawRect, cornerRadius: drawRect.height / 2)
            : UIBezierPath(ovalIn: drawRect)

        let fill = pressed ? baseColor.withAlphaComponent(1.0) : baseColor.withAlphaComponent(0.84)
        ctx.setFillColor(fill.cgColor)
        ctx.addPath(path.cgPath)
        ctx.fillPath()

        ctx.setStrokeColor(UIColor.white.withAlphaComponent(pressed ? 0.65 : 0.22).cgColor)
        ctx.setLineWidth(pressed ? 2.0 : 1.2)
        ctx.addPath(path.cgPath)
        ctx.strokePath()

        let fontSize: CGFloat = isPill ? 10 : 18
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .black),
            .foregroundColor: UIColor.white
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
