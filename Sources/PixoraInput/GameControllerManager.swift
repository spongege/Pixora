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
    @Published public private(set) var profiles: ControllerProfiles
    private static let profileKey = "pixora.controllerProfiles.v1"
    private var system: ConsoleSystem?
    private var held: [Int: [HardwareButtonSlot: PadBinding]] = [:]
    public var onShortcut: ((PadShortcut) -> Void)?

    public func activate(_ system: ConsoleSystem?) {
        self.system = system
        clearInputs()
    }

    public func profile(system: ConsoleSystem, controller: String?) -> ControllerButtonMapping {
        profiles.resolve(system: system, controller: controller, legacy: mapping)
    }

    public func saveProfile(_ value: ControllerButtonMapping?, system: ConsoleSystem, controller: String?) {
        profiles.set(value, system: system, controller: controller)
        UserDefaults.standard.set(try? JSONEncoder().encode(profiles), forKey: Self.profileKey)
    }

    private func clearInputs() {
        held.removeAll()
        states.removeAll()
        dpadStates.removeAll()
        stickDigitalStates.removeAll()
        analogStates.removeAll()
        for player in 0..<4 {
            onInputChanged?([], player)
            onAnalogChanged?(.zero, player)
        }
    }

    public var hasHardwareController: Bool { !connectedControllers.isEmpty }

    public var onInputChanged: ((ControllerState, Int) -> Void)?
    public var onAnalogChanged: ((AnalogStickState, Int) -> Void)?
    public var onMenuTriggered: (() -> Void)?
    /// Optional one-shot capture handler used by the interactive controller remapper UI.
    public var onCaptureButtonSlot: ((HardwareButtonSlot) -> Void)?

    private var bindingGeneration = 0
    private var deviceIDs: [ObjectIdentifier: String] = [:]
    private var states: [Int: ControllerState] = [:]
    private var dpadStates: [Int: ControllerState] = [:]
    private var stickDigitalStates: [Int: ControllerState] = [:]
    private var analogStates: [Int: AnalogStickState] = [:]
    private var customPlayerOverrides: [String: Int] = [:]
    private var observers: [NSObjectProtocol] = []

    private static let stickDigitalThreshold: Float = 0.33
    private static let analogDeadzone: Float = 0.08

    public init() {
        self.profiles = UserDefaults.standard.data(forKey: Self.profileKey).flatMap {
            try? JSONDecoder().decode(ControllerProfiles.self, from: $0)
        } ?? ControllerProfiles()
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
        if let old = connectedControllers.first(where: { $0.id == id }),
           let occupant = connectedControllers.first(where: { $0.playerIndex == clamped && $0.id != id }) {
            customPlayerOverrides[occupant.id] = old.playerIndex
        }
        customPlayerOverrides[id] = clamped
        refreshControllers()
    }

    public func resetMapping() {
        mapping = ControllerButtonMapping()
    }

    public func refreshControllers() {
        let active = GCController.controllers().filter { $0.extendedGamepad != nil || $0.microGamepad != nil }
        clearInputs()
        bindingGeneration += 1
        let current = Set(active.map { ObjectIdentifier($0) })
        deviceIDs = deviceIDs.filter { current.contains($0.key) }
        var used = Set(deviceIDs.values)
        var infos: [ConnectedControllerInfo] = []
        var activePlayers = Set<Int>()

        for (index, controller) in active.prefix(4).enumerated() {
            let family = (controller.vendorName ?? "Game Controller") + " · " + controller.productCategory
            let object = ObjectIdentifier(controller)
            let cid: String
            if let existing = deviceIDs[object] {
                cid = existing
            } else {
                var ordinal = 1
                while used.contains("\(family) #\(ordinal)") { ordinal += 1 }
                cid = "\(family) #\(ordinal)"
                deviceIDs[object] = cid
                used.insert(cid)
            }
            let preferred = customPlayerOverrides[cid] ?? index
            let player = activePlayers.contains(preferred) ? ((0..<4).first { !activePlayers.contains($0) } ?? index) : preferred
            controller.playerIndex = gcPlayerIndex(for: player)
            bind(controller: controller, player: player, profileID: cid)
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

    private func bind(controller: GCController, player: Int, profileID: String) {
        let generation = bindingGeneration
        let profile = controller.physicalInputProfile

        let handleSlot: (HardwareButtonSlot, Bool) -> Void = { [weak self] slot, pressed in
            Task { @MainActor [weak self] in
                guard let self, self.bindingGeneration == generation else { return }
                if pressed, let capture = self.onCaptureButtonSlot {
                    self.onCaptureButtonSlot = nil
                    capture(slot)
                    return
                }
                if pressed {
                    guard self.held[player]?[slot] == nil else { return }
                    let map = self.system.map { self.profile(system: $0, controller: profileID) } ?? self.mapping
                    let binding = map.binding(for: slot)
                    self.held[player, default: [:]][slot] = binding
                    if case .shortcut(let action) = binding { self.onShortcut?(action) }
                } else {
                    self.held[player]?[slot] = nil
                }
                var current = ControllerState()
                if let active = self.held[player] {
                    for case .button(let button) in active.values { current.set(button, pressed: true) }
                }
                self.states[player] = current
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
                    guard let self, self.bindingGeneration == generation else { return }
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
                    guard let self, self.bindingGeneration == generation else { return }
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
                    guard let self, self.bindingGeneration == generation else { return }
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
