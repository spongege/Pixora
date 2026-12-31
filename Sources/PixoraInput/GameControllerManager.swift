import Foundation
import Combine
import GameController
import PixoraCore

public struct ConnectedControllerInfo: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let category: String
    public let playerIndex: Int
}

/// Discovers and binds MFi, PlayStation, Xbox, Backbone, and Nintendo Switch controllers on macOS and iPhone,
/// supporting up to 4 players, interactive button remapping, Nintendo A/B swap, triggers, and continuous dual analog sticks.
@MainActor
public final class GameControllerManager: ObservableObject {
    @Published public private(set) var connectedControllers: [ConnectedControllerInfo] = []
    @Published public var mapping: ControllerButtonMapping {
        didSet { mapping.save() }
    }
    public var hasHardwareController: Bool { !connectedControllers.isEmpty }

    public var onInputChanged: ((ControllerState, Int) -> Void)?
    public var onAnalogChanged: ((AnalogStickState, Int) -> Void)?
    public var onMenuTriggered: (() -> Void)?
    /// Optional one-shot capture handler used by the interactive controller remapper UI.
    public var onCaptureButtonSlot: ((HardwareButtonSlot) -> Void)?

    private var states: [Int: ControllerState] = [:]
    private var dpadStates: [Int: ControllerState] = [:]
    private var stickDigitalStates: [Int: ControllerState] = [:]
    private var analogStates: [Int: AnalogStickState] = [:]
    private var customPlayerOverrides: [String: Int] = [:]
    private var observers: [NSObjectProtocol] = []

    private static let stickDigitalThreshold: Float = 0.33
    private static let analogDeadzone: Float = 0.08

    public init() {
        self.mapping = ControllerButtonMapping.load()
        startDiscovery()
    }

    public func startDiscovery() {
        guard observers.isEmpty else { return }
        let nc = NotificationCenter.default

        let connectObs = nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshControllers() }
        }
        let disconnectObs = nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshControllers() }
        }
        observers = [connectObs, disconnectObs]

        refreshControllers()
        GCController.startWirelessControllerDiscovery {}
    }

    public func stopDiscovery() {
        GCController.stopWirelessControllerDiscovery()
        for obs in observers {
            NotificationCenter.default.removeObserver(obs)
        }
        observers.removeAll()
    }

    public func assignController(id: String, toPlayer player: Int) {
        let clamped = max(0, min(player, 3))
        customPlayerOverrides[id] = clamped
        refreshControllers()
    }

    public func resetMapping() {
        mapping = ControllerButtonMapping()
    }

    public func refreshControllers() {
        let active = GCController.controllers().filter { $0.extendedGamepad != nil || $0.microGamepad != nil }
        var infos: [ConnectedControllerInfo] = []
        var activePlayers = Set<Int>()

        for (index, controller) in active.prefix(4).enumerated() {
            let cid = "\(index)_\(controller.vendorName ?? "controller")"
            let player = customPlayerOverrides[cid] ?? index
            controller.playerIndex = gcPlayerIndex(for: player)
            bind(controller: controller, player: player)
            activePlayers.insert(player)
            infos.append(ConnectedControllerInfo(
                id: cid,
                name: controller.vendorName ?? "Game Controller",
                category: controller.productCategory,
                playerIndex: player
            ))
        }

        for player in 0..<4 where !activePlayers.contains(player) {
            states[player] = []
            dpadStates[player] = []
            stickDigitalStates[player] = []
            analogStates[player] = .zero
            onInputChanged?([], player)
            onAnalogChanged?(.zero, player)
        }

        connectedControllers = infos
    }

    private func gcPlayerIndex(for idx: Int) -> GCControllerPlayerIndex {
        switch idx {
        case 0: return .index1
        case 1: return .index2
        case 2: return .index3
        case 3: return .index4
        default: return .indexUnset
        }
    }

    private func bind(controller: GCController, player: Int) {
        let profile = controller.physicalInputProfile

        let handleSlot: (HardwareButtonSlot, Bool) -> Void = { [weak self] slot, pressed in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if pressed, let capture = self.onCaptureButtonSlot {
                    self.onCaptureButtonSlot = nil
                    capture(slot)
                    return
                }
                let btn = self.mapping.retroButton(for: slot)
                var cur = self.states[player] ?? []
                cur.set(btn, pressed: pressed)
                self.states[player] = cur
                self.emitMerged(player: player)
            }
        }

        profile.buttons[GCInputButtonA]?.pressedChangedHandler = { _, _, p in handleSlot(.faceA, p) }
        profile.buttons[GCInputButtonB]?.pressedChangedHandler = { _, _, p in handleSlot(.faceB, p) }
        profile.buttons[GCInputButtonX]?.pressedChangedHandler = { _, _, p in handleSlot(.faceX, p) }
        profile.buttons[GCInputButtonY]?.pressedChangedHandler = { _, _, p in handleSlot(.faceY, p) }
        profile.buttons[GCInputLeftShoulder]?.pressedChangedHandler = { _, _, p in handleSlot(.l1, p) }
        profile.buttons[GCInputRightShoulder]?.pressedChangedHandler = { _, _, p in handleSlot(.r1, p) }
        profile.buttons[GCInputLeftTrigger]?.pressedChangedHandler = { _, _, p in handleSlot(.l2, p) }
        profile.buttons[GCInputRightTrigger]?.pressedChangedHandler = { _, _, p in handleSlot(.r2, p) }
        profile.buttons[GCInputLeftThumbstickButton]?.pressedChangedHandler = { _, _, p in handleSlot(.l3, p) }
        profile.buttons[GCInputRightThumbstickButton]?.pressedChangedHandler = { _, _, p in handleSlot(.r3, p) }
        profile.buttons[GCInputButtonOptions]?.pressedChangedHandler = { _, _, p in handleSlot(.options, p) }

        if let homeBtn = profile.buttons[GCInputButtonHome] {
            homeBtn.preferredSystemGestureState = .disabled
            homeBtn.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor [weak self] in self?.onMenuTriggered?() }
            }
            profile.buttons[GCInputButtonMenu]?.pressedChangedHandler = { _, _, p in handleSlot(.menu, p) }
        } else {
            profile.buttons[GCInputButtonMenu]?.pressedChangedHandler = { _, _, p in handleSlot(.menu, p) }
        }

        if let dpad = profile.dpads[GCInputDirectionPad] {
            dpad.valueChangedHandler = { [weak self] _, x, y in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    var d: ControllerState = []
                    if x < -0.5 { d.insert(.left) }
                    if x > 0.5  { d.insert(.right) }
                    if y > 0.5  { d.insert(.up) }
                    if y < -0.5 { d.insert(.down) }
                    self.dpadStates[player] = d
                    self.emitMerged(player: player)
                }
            }
        }

        if let leftStick = profile.dpads[GCInputLeftThumbstick] {
            let threshold = Self.stickDigitalThreshold
            leftStick.valueChangedHandler = { [weak self] _, x, y in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    var d: ControllerState = []
                    if x < -threshold { d.insert(.left) }
                    if x > threshold  { d.insert(.right) }
                    if y > threshold  { d.insert(.up) }
                    if y < -threshold { d.insert(.down) }
                    self.stickDigitalStates[player] = d
                    self.emitMerged(player: player)

                    var a = self.analogStates[player] ?? .zero
                    a.lx = Self.scaleAxis(x)
                    a.ly = Self.scaleAxis(-y)
                    self.analogStates[player] = a
                    self.onAnalogChanged?(a, player)
                }
            }
        }

        if let rightStick = profile.dpads[GCInputRightThumbstick] {
            rightStick.valueChangedHandler = { [weak self] _, x, y in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    var a = self.analogStates[player] ?? .zero
                    a.rx = Self.scaleAxis(x)
                    a.ry = Self.scaleAxis(-y)
                    self.analogStates[player] = a
                    self.onAnalogChanged?(a, player)
                }
            }
        }
    }

    private static func scaleAxis(_ value: Float) -> Int16 {
        if abs(value) < analogDeadzone { return 0 }
        let clamped = max(-1.0, min(1.0, value))
        return Int16(clamped * 32767.0)
    }

    private func emitMerged(player: Int) {
        let merged = (states[player] ?? [])
            .union(dpadStates[player] ?? [])
            .union(stickDigitalStates[player] ?? [])
        onInputChanged?(merged, player)
    }
}
