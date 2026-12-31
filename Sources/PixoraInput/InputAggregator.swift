import Foundation
import Combine
import PixoraCore

/// Merges touch controls, keyboard keys, sustained (hold-locked) buttons, turbo auto-fire, and hardware controllers.
@MainActor
public final class InputAggregator: ObservableObject {
    public var onCombinedStateChanged: ((ControllerState, Int) -> Void)?
    public var onAnalogStateChanged: ((AnalogStickState, Int) -> Void)?

    @Published public private(set) var sustainedButtons: Set<RetroButton> = []
    @Published public private(set) var turboButtons: Set<RetroButton> = []

    private var touchState: ControllerState = []
    private var keyboardState: ControllerState = []
    private var hardwareStates: [Int: ControllerState] = [:]
    private var touchAnalog: AnalogStickState = .zero
    private var hardwareAnalogs: [Int: AnalogStickState] = [:]
    private var turboTimer: Timer?
    private var turboPhaseOn: Bool = true

    public init() {}

    public func updateTouch(_ state: ControllerState) {
        guard state != touchState else { return }
        touchState = state
        emit(player: 0)
    }

    public func updateKeyboard(button: RetroButton, pressed: Bool) {
        var next = keyboardState
        next.set(button, pressed: pressed)
        guard next != keyboardState else { return }
        keyboardState = next
        emit(player: 0)
    }

    public func isSustained(_ button: RetroButton) -> Bool {
        sustainedButtons.contains(button)
    }

    @discardableResult
    public func toggleSustained(_ button: RetroButton) -> Bool {
        let active: Bool
        if sustainedButtons.contains(button) {
            sustainedButtons.remove(button)
            active = false
        } else {
            sustainedButtons.insert(button)
            active = true
        }
        emit(player: 0)
        return active
    }

    public func clearSustained() {
        guard !sustainedButtons.isEmpty else { return }
        sustainedButtons.removeAll()
        emit(player: 0)
    }

    public func isTurbo(_ button: RetroButton) -> Bool {
        turboButtons.contains(button)
    }

    @discardableResult
    public func toggleTurbo(_ button: RetroButton) -> Bool {
        let active: Bool
        if turboButtons.contains(button) {
            turboButtons.remove(button)
            active = false
        } else {
            turboButtons.insert(button)
            active = true
        }
        syncTurboTimer()
        emit(player: 0)
        return active
    }

    public func clearTurbo() {
        guard !turboButtons.isEmpty else { return }
        turboButtons.removeAll()
        syncTurboTimer()
        emit(player: 0)
    }

    public func updateTouchAnalog(_ analog: AnalogStickState) {
        guard analog != touchAnalog else { return }
        touchAnalog = analog
        emitAnalog(player: 0)
    }

    public func updateHardware(_ state: ControllerState, player: Int) {
        guard hardwareStates[player] != state else { return }
        hardwareStates[player] = state
        emit(player: player)
    }

    public func updateHardwareAnalog(_ analog: AnalogStickState, player: Int) {
        guard hardwareAnalogs[player] != analog else { return }
        hardwareAnalogs[player] = analog
        emitAnalog(player: player)
    }

    public func resetAll() {
        touchState = []
        keyboardState = []
        sustainedButtons.removeAll()
        turboButtons.removeAll()
        hardwareStates = [:]
        touchAnalog = .zero
        hardwareAnalogs = [:]
        syncTurboTimer()
        for player in 0..<4 {
            emit(player: player)
            emitAnalog(player: player)
        }
    }

    private func emitAnalog(player: Int) {
        let hw = hardwareAnalogs[player] ?? .zero
        if player != 0 {
            onAnalogStateChanged?(hw, player)
            return
        }
        // Prefer whichever stick has larger deflection
        let lx = abs(Int(touchAnalog.lx)) >= abs(Int(hw.lx)) ? touchAnalog.lx : hw.lx
        let ly = abs(Int(touchAnalog.ly)) >= abs(Int(hw.ly)) ? touchAnalog.ly : hw.ly
        let rx = abs(Int(touchAnalog.rx)) >= abs(Int(hw.rx)) ? touchAnalog.rx : hw.rx
        let ry = abs(Int(touchAnalog.ry)) >= abs(Int(hw.ry)) ? touchAnalog.ry : hw.ry
        onAnalogStateChanged?(AnalogStickState(lx: lx, ly: ly, rx: rx, ry: ry), 0)
    }

    private func syncTurboTimer() {
        if turboButtons.isEmpty {
            turboTimer?.invalidate()
            turboTimer = nil
            turboPhaseOn = true
            return
        }
        if turboTimer == nil {
            // 15Hz rapid-fire pulse (30Hz toggle)
            turboTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.turboPhaseOn.toggle()
                    self.emit(player: 0)
                }
            }
        }
    }

    private func emit(player: Int) {
        let hw = hardwareStates[player] ?? []
        if player != 0 {
            onCombinedStateChanged?(hw, player)
            return
        }

        var sustainedMask: ControllerState = []
        for btn in sustainedButtons {
            sustainedMask.insert(ControllerState(rawValue: btn.bitMask))
        }

        var combined = touchState.union(keyboardState).union(sustainedMask).union(hw)

        // Apply turbo pulsing to enabled turbo buttons (either continuously or when pressed)
        if !turboButtons.isEmpty {
            for btn in turboButtons {
                let mask = ControllerState(rawValue: btn.bitMask)
                if turboPhaseOn {
                    combined.insert(mask)
                } else {
                    combined.remove(mask)
                }
            }
        }

        onCombinedStateChanged?(combined, 0)
    }
}
