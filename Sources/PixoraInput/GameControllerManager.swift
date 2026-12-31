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

/// Discovers and binds MFi, PlayStation, Xbox, and Nintendo Switch controllers on macOS and iPhone.
@MainActor
public final class GameControllerManager: ObservableObject {
    @Published public private(set) var connectedControllers: [ConnectedControllerInfo] = []
    public var hasHardwareController: Bool { !connectedControllers.isEmpty }

    public var onInputChanged: ((ControllerState, Int) -> Void)?
    public var onMenuTriggered: (() -> Void)?

    private var states: [Int: ControllerState] = [0: [], 1: []]
    private var dpadStates: [Int: ControllerState] = [0: [], 1: []]
    private var stickStates: [Int: ControllerState] = [0: [], 1: []]
    private var observers: [NSObjectProtocol] = []

    private static let stickThreshold: Float = 0.33

    public init() {
        startDiscovery()
    }

    public func startDiscovery() {
        guard observers.isEmpty else { return }
        let nc = NotificationCenter.default

        let connectObs = nc.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshControllers()
            }
        }
        let disconnectObs = nc.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshControllers()
            }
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

    public func refreshControllers() {
        let active = GCController.controllers().filter { $0.extendedGamepad != nil || $0.microGamepad != nil }
        var infos: [ConnectedControllerInfo] = []

        for (index, controller) in active.prefix(2).enumerated() {
            controller.playerIndex = (index == 0) ? .index1 : .index2
            bind(controller: controller, player: index)
            infos.append(ConnectedControllerInfo(
                id: "\(index)_\(controller.vendorName ?? "controller")",
                name: controller.vendorName ?? "Game Controller",
                category: controller.productCategory,
                playerIndex: index
            ))
        }

        // Clear disconnected players' states
        for player in active.count..<2 {
            states[player] = []
            dpadStates[player] = []
            stickStates[player] = []
            onInputChanged?([], player)
        }

        connectedControllers = infos
    }

    private func bind(controller: GCController, player: Int) {
        let profile = controller.physicalInputProfile

        let setBtn: (RetroButton, Bool) -> Void = { [weak self] btn, pressed in
            Task { @MainActor [weak self] in
                guard let self else { return }
                var cur = self.states[player] ?? []
                cur.set(btn, pressed: pressed)
                self.states[player] = cur
                self.emitMerged(player: player)
            }
        }

        profile.buttons[GCInputButtonA]?.pressedChangedHandler = { _, _, p in setBtn(.a, p) }
        profile.buttons[GCInputButtonB]?.pressedChangedHandler = { _, _, p in setBtn(.b, p) }
        profile.buttons[GCInputButtonX]?.pressedChangedHandler = { _, _, p in setBtn(.x, p) }
        profile.buttons[GCInputButtonY]?.pressedChangedHandler = { _, _, p in setBtn(.y, p) }
        profile.buttons[GCInputLeftShoulder]?.pressedChangedHandler = { _, _, p in setBtn(.l, p) }
        profile.buttons[GCInputRightShoulder]?.pressedChangedHandler = { _, _, p in setBtn(.r, p) }
        profile.buttons[GCInputButtonOptions]?.pressedChangedHandler = { _, _, p in setBtn(.select, p) }

        // If controller has a dedicated Home button (DualSense, Xbox, Switch Pro), map Home -> Pause Menu & Menu -> Start
        if let homeBtn = profile.buttons[GCInputButtonHome] {
            homeBtn.preferredSystemGestureState = .disabled
            homeBtn.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed else { return }
                Task { @MainActor [weak self] in self?.onMenuTriggered?() }
            }
            profile.buttons[GCInputButtonMenu]?.pressedChangedHandler = { _, _, p in setBtn(.start, p) }
        } else {
            profile.buttons[GCInputButtonMenu]?.pressedChangedHandler = { _, _, p in setBtn(.start, p) }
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

        if let stick = profile.dpads[GCInputLeftThumbstick] {
            let threshold = Self.stickThreshold
            stick.valueChangedHandler = { [weak self] _, x, y in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    var s: ControllerState = []
                    if x < -threshold { s.insert(.left) }
                    if x > threshold  { s.insert(.right) }
                    if y > threshold  { s.insert(.up) }
                    if y < -threshold { s.insert(.down) }
                    self.stickStates[player] = s
                    self.emitMerged(player: player)
                }
            }
        }
    }

    private func emitMerged(player: Int) {
        let merged = (states[player] ?? [])
            .union(dpadStates[player] ?? [])
            .union(stickStates[player] ?? [])
        onInputChanged?(merged, player)
    }
}
