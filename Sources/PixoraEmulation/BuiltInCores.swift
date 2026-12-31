import Foundation
import PixoraCore
import PixoraCCores

// MARK: - Built-in CHIP-8 Core

public final class Chip8Core: EmulatorCore {
    public static let identifier = "pixora.builtin.chip8"

    public let coreID: String = Chip8Core.identifier
    public let displayName: String = "Pixora CHIP-8"
    public let system: ConsoleSystem = .chip8
    public var videoWidth: Int { Int(PX_CHIP8_WIDTH) }
    public var videoHeight: Int { Int(PX_CHIP8_HEIGHT) }
    public var aspectRatio: Double { ConsoleSystem.chip8.displayAspectRatio }
    public var targetFPS: Double { 60.0 }
    public var sampleRate: Double { 44100.0 }

    private var handle: OpaquePointer?

    public init() {
        self.handle = px_chip8_create()
    }

    deinit {
        shutdown()
    }

    public func loadROM(url: URL, data: Data) throws {
        guard let h = handle else { throw EmulationError.coreLoadFailed("CHIP-8 instance unavailable") }
        let ok = data.withUnsafeBytes { buf -> Bool in
            guard let ptr = buf.bindMemory(to: UInt8.self).baseAddress else { return false }
            return px_chip8_load_rom(h, ptr, data.count)
        }
        if !ok {
            throw EmulationError.romLoadFailed("Invalid or oversized CHIP-8 ROM (\(data.count) bytes).")
        }
    }

    public func reset() {
        guard let h = handle else { return }
        px_chip8_reset(h)
    }

    public func setInput(_ state: ControllerState, player: Int) {
        guard player == 0, let h = handle else { return }
        px_chip8_set_buttons(h, state.rawValue)
    }

    public func stepFrame(audioRing: OpaquePointer?) {
        guard let h = handle else { return }
        px_chip8_step_frame(h, audioRing)
    }

    public func withFramebuffer(_ body: (UnsafePointer<UInt32>, Int, Int) -> Void) {
        guard let h = handle, let ptr = px_chip8_framebuffer(h) else { return }
        body(ptr, videoWidth, videoHeight)
    }

    public func saveState() throws -> Data {
        guard let h = handle else { throw EmulationError.stateSaveFailed }
        let size = px_chip8_state_size(h)
        var data = Data(count: size)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ptr = buf.bindMemory(to: UInt8.self).baseAddress else { return false }
            return px_chip8_save_state(h, ptr, size)
        }
        guard ok else { throw EmulationError.stateSaveFailed }
        return data
    }

    public func loadState(_ data: Data) throws {
        guard let h = handle else { throw EmulationError.stateLoadFailed("Core unavailable") }
        let ok = data.withUnsafeBytes { buf -> Bool in
            guard let ptr = buf.bindMemory(to: UInt8.self).baseAddress else { return false }
            return px_chip8_load_state(h, ptr, data.count)
        }
        if !ok { throw EmulationError.stateLoadFailed("Corrupted or incompatible CHIP-8 state.") }
    }

    public func exportBatteryRAM() -> Data? { nil }
    public func importBatteryRAM(_ data: Data) {}
    public var isBatteryRAMDirty: Bool { false }
    public func clearBatteryRAMDirty() {}

    public func shutdown() {
        if let h = handle {
            px_chip8_destroy(h)
            handle = nil
        }
    }
}

// MARK: - Built-in Game Boy / Game Boy Color Core

public final class GameBoyCore: EmulatorCore {
    public static let identifier = "pixora.builtin.gb"

    public let coreID: String = GameBoyCore.identifier
    public let displayName: String = "Pixora Game Boy / GBC"
    public private(set) var system: ConsoleSystem
    public var videoWidth: Int { Int(PX_GB_WIDTH) }
    public var videoHeight: Int { Int(PX_GB_HEIGHT) }
    public var aspectRatio: Double { ConsoleSystem.gb.displayAspectRatio }
    public var targetFPS: Double { 59.7275 }
    public var sampleRate: Double { Double(PX_GB_AUDIO_RATE) }

    private var handle: OpaquePointer?

    public init(system: ConsoleSystem = .gb) {
        self.system = system
        self.handle = px_gb_create()
    }

    deinit {
        shutdown()
    }

    public func loadROM(url: URL, data: Data) throws {
        guard let h = handle else { throw EmulationError.coreLoadFailed("Game Boy core unavailable") }
        let ok = data.withUnsafeBytes { buf -> Bool in
            guard let ptr = buf.bindMemory(to: UInt8.self).baseAddress else { return false }
            return px_gb_load_rom(h, ptr, data.count)
        }
        if !ok {
            throw EmulationError.romLoadFailed("Invalid Game Boy ROM image.")
        }
        self.system = px_gb_is_cgb(h) ? .gbc : .gb
    }

    public func reset() {
        guard let h = handle else { return }
        px_gb_reset(h)
    }

    public func setInput(_ state: ControllerState, player: Int) {
        guard player == 0, let h = handle else { return }
        px_gb_set_buttons(h, state.rawValue)
    }

    public func stepFrame(audioRing: OpaquePointer?) {
        guard let h = handle else { return }
        px_gb_step_frame(h, audioRing)
    }

    public func withFramebuffer(_ body: (UnsafePointer<UInt32>, Int, Int) -> Void) {
        guard let h = handle, let ptr = px_gb_framebuffer(h) else { return }
        body(ptr, videoWidth, videoHeight)
    }

    public func saveState() throws -> Data {
        guard let h = handle else { throw EmulationError.stateSaveFailed }
        let size = px_gb_state_size(h)
        var data = Data(count: size)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ptr = buf.bindMemory(to: UInt8.self).baseAddress else { return false }
            return px_gb_save_state(h, ptr, size)
        }
        guard ok else { throw EmulationError.stateSaveFailed }
        return data
    }

    public func loadState(_ data: Data) throws {
        guard let h = handle else { throw EmulationError.stateLoadFailed("Core unavailable") }
        let ok = data.withUnsafeBytes { buf -> Bool in
            guard let ptr = buf.bindMemory(to: UInt8.self).baseAddress else { return false }
            return px_gb_load_state(h, ptr, data.count)
        }
        if !ok { throw EmulationError.stateLoadFailed("Corrupted or incompatible Game Boy state.") }
    }

    public func exportBatteryRAM() -> Data? {
        guard let h = handle else { return nil }
        let size = px_gb_sram_size(h)
        guard size > 0, let ptr = px_gb_sram_data(h) else { return nil }
        return Data(bytes: ptr, count: size)
    }

    public func importBatteryRAM(_ data: Data) {
        guard let h = handle, !data.isEmpty else { return }
        data.withUnsafeBytes { buf in
            if let ptr = buf.bindMemory(to: UInt8.self).baseAddress {
                _ = px_gb_load_sram(h, ptr, data.count)
            }
        }
    }

    public var isBatteryRAMDirty: Bool {
        guard let h = handle else { return false }
        return px_gb_sram_dirty(h)
    }

    public func clearBatteryRAMDirty() {
        guard let h = handle else { return }
        px_gb_clear_sram_dirty(h)
    }

    public func shutdown() {
        if let h = handle {
            px_gb_destroy(h)
            handle = nil
        }
    }
}

// MARK: - Built-in NES Core

public final class NESCore: EmulatorCore {
    public static let identifier = "pixora.builtin.nes"

    public let coreID: String = NESCore.identifier
    public let displayName: String = "Pixora NES"
    public let system: ConsoleSystem = .nes
    public var videoWidth: Int { Int(PX_NES_WIDTH) }
    public var videoHeight: Int { Int(PX_NES_HEIGHT) }
    public var aspectRatio: Double { ConsoleSystem.nes.displayAspectRatio }
    public var targetFPS: Double { 60.0988 }
    public var sampleRate: Double { Double(PX_NES_AUDIO_RATE) }

    private var handle: OpaquePointer?

    public init() {
        self.handle = px_nes_create()
    }

    deinit {
        shutdown()
    }

    public func loadROM(url: URL, data: Data) throws {
        guard let h = handle else { throw EmulationError.coreLoadFailed("NES core unavailable") }
        let ok = data.withUnsafeBytes { buf -> Bool in
            guard let ptr = buf.bindMemory(to: UInt8.self).baseAddress else { return false }
            return px_nes_load_rom(h, ptr, data.count)
        }
        if !ok {
            throw EmulationError.romLoadFailed("Invalid iNES ROM image.")
        }
    }

    public func reset() {
        guard let h = handle else { return }
        px_nes_reset(h)
    }

    public func setInput(_ state: ControllerState, player: Int) {
        guard let h = handle else { return }
        px_nes_set_buttons(h, Int32(player), state.rawValue)
    }

    public func stepFrame(audioRing: OpaquePointer?) {
        guard let h = handle else { return }
        px_nes_step_frame(h, audioRing)
    }

    public func withFramebuffer(_ body: (UnsafePointer<UInt32>, Int, Int) -> Void) {
        guard let h = handle, let ptr = px_nes_framebuffer(h) else { return }
        body(ptr, videoWidth, videoHeight)
    }

    public func saveState() throws -> Data {
        guard let h = handle else { throw EmulationError.stateSaveFailed }
        let size = px_nes_state_size(h)
        var data = Data(count: size)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ptr = buf.bindMemory(to: UInt8.self).baseAddress else { return false }
            return px_nes_save_state(h, ptr, size)
        }
        guard ok else { throw EmulationError.stateSaveFailed }
        return data
    }

    public func loadState(_ data: Data) throws {
        guard let h = handle else { throw EmulationError.stateLoadFailed("Core unavailable") }
        let ok = data.withUnsafeBytes { buf -> Bool in
            guard let ptr = buf.bindMemory(to: UInt8.self).baseAddress else { return false }
            return px_nes_load_state(h, ptr, data.count)
        }
        if !ok { throw EmulationError.stateLoadFailed("Corrupted or incompatible NES state.") }
    }

    public func exportBatteryRAM() -> Data? {
        guard let h = handle else { return nil }
        let size = px_nes_sram_size(h)
        guard size > 0, let ptr = px_nes_sram_data(h) else { return nil }
        return Data(bytes: ptr, count: size)
    }

    public func importBatteryRAM(_ data: Data) {
        guard let h = handle, !data.isEmpty else { return }
        data.withUnsafeBytes { buf in
            if let ptr = buf.bindMemory(to: UInt8.self).baseAddress {
                _ = px_nes_load_sram(h, ptr, data.count)
            }
        }
    }

    public var isBatteryRAMDirty: Bool {
        guard let h = handle else { return false }
        return px_nes_sram_dirty(h)
    }

    public func clearBatteryRAMDirty() {
        guard let h = handle else { return }
        px_nes_clear_sram_dirty(h)
    }

    public func shutdown() {
        if let h = handle {
            px_nes_destroy(h)
            handle = nil
        }
    }
}
