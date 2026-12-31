import Foundation
import PixoraCore

/// Merges touch controls, keyboard keys, sustained (hold-locked) buttons, and hardware controllers.
@MainActor
public final class InputAggregator {
    public var onCombinedStateChanged: ((ControllerState, Int) -> Void)?

    private var touchState: ControllerState = []
    private var keyboardState: ControllerState = []
    private var sustainedState: ControllerState = []
    private var hardwareStates: [Int: ControllerState] = [0: [], 1: []]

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

    public func toggleSustained(_ button: RetroButton) -> Bool {
        let mask = ControllerState(rawValue: button.bitMask)
        let active: Bool
        if sustainedState.contains(mask) {
            sustainedState.remove(mask)
            active = false
        } else {
            sustainedState.insert(mask)
            active = true
        }
        emit(player: 0)
        return active
    }

    public func clearSustained() {
        guard !sustainedState.isEmpty else { return }
        sustainedState = []
        emit(player: 0)
    }

    public func updateHardware(_ state: ControllerState, player: Int) {
        guard hardwareStates[player] != state else { return }
        hardwareStates[player] = state
        emit(player: player)
    }

    public func resetAll() {
        touchState = []
        keyboardState = []
        sustainedState = []
        hardwareStates = [0: [], 1: []]
        emit(player: 0)
        emit(player: 1)
    }

    private func emit(player: Int) {
        let hw = hardwareStates[player] ?? []
        let combined: ControllerState = (player == 0)
            ? touchState.union(keyboardState).union(sustainedState).union(hw)
            : hw
        onCombinedStateChanged?(combined, player)
    }
}
