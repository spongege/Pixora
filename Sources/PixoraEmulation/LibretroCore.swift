import Foundation
import CryptoKit
import PixoraCore
import PixoraCCores

/// Dynamic Libretro-compatible external core bridge for user-provided `.dylib` / `.framework` cores
/// (e.g. GBA, SNES, Sega Genesis / Mega Drive, or alternative NES/GBC cores).
public final class LibretroCore: EmulatorCore {
    public let coreID: String
    public private(set) var displayName: String
    public let system: ConsoleSystem
    public private(set) var videoWidth: Int
    public private(set) var videoHeight: Int
    public private(set) var aspectRatio: Double
    public private(set) var targetFPS: Double = 60.0
    public private(set) var sampleRate: Double = 44100.0

    private var handle: OpaquePointer?
    private var lastSavedSRAMDigest: SHA256.Digest?

    public init(descriptor: CoreDescriptor, system: ConsoleSystem, paths: PixoraPaths) throws {
        guard let binaryURL = descriptor.binaryURL else {
            throw EmulationError.coreLoadFailed("Missing binary path for external core '\(descriptor.id)'.")
        }
        self.coreID = descriptor.id
        self.displayName = descriptor.displayName
        self.system = system
        self.videoWidth = system.nativeWidth
        self.videoHeight = system.nativeHeight
        self.aspectRatio = system.displayAspectRatio

        guard let host = paths.biosDirectory.path.withCString({ sysDir in
            paths.batterySavesDirectory.path.withCString { saveDir in
                px_libretro_create(sysDir, saveDir)
            }
        }) else {
            throw EmulationError.coreLoadFailed("Failed to allocate external core host.")
        }

        var errBuf = [CChar](repeating: 0, count: 512)
        let loaded = binaryURL.path.withCString { pathPtr in
            px_libretro_load_core(host, pathPtr, &errBuf, errBuf.count)
        }
        guard loaded else {
            px_libretro_destroy(host)
            let msg = String(cString: errBuf)
            throw EmulationError.coreLoadFailed(msg.isEmpty ? "Unknown dlopen error." : msg)
        }

        self.handle = host
        refreshInfo()
    }

    deinit {
        shutdown()
    }

    public func loadROM(url: URL, data: Data) throws {
        guard let h = handle else { throw EmulationError.coreLoadFailed("External core is shut down.") }
        let ok = url.path.withCString { pathPtr in
            data.withUnsafeBytes { buf -> Bool in
                guard let ptr = buf.bindMemory(to: UInt8.self).baseAddress else { return false }
                return px_libretro_load_game(h, pathPtr, ptr, data.count)
            }
        }
        if !ok {
            throw EmulationError.romLoadFailed("External core '\(displayName)' rejected ROM \(url.lastPathComponent).")
        }
        refreshInfo()
        snapshotSRAMDigest()
    }

    public func reset() {
        guard let h = handle else { return }
        px_libretro_reset(h)
    }

    public func setInput(_ state: ControllerState, player: Int) {
        guard let h = handle else { return }
        px_libretro_set_buttons(h, Int32(player), state.rawValue)
    }

    public func stepFrame(audioRing: OpaquePointer?) {
        guard let h = handle else { return }
        px_libretro_step_frame(h, audioRing)
        var w: UInt32 = 0
        var hgt: UInt32 = 0
        if px_libretro_framebuffer(h, &w, &hgt) != nil, w > 0, hgt > 0 {
            videoWidth = Int(w)
            videoHeight = Int(hgt)
        }
    }

    public func withFramebuffer(_ body: (UnsafePointer<UInt32>, Int, Int) -> Void) {
        guard let h = handle else { return }
        var w: UInt32 = 0
        var hgt: UInt32 = 0
        guard let ptr = px_libretro_framebuffer(h, &w, &hgt), w > 0, hgt > 0 else { return }
        body(ptr, Int(w), Int(hgt))
    }

    public func saveState() throws -> Data {
        guard let h = handle else { throw EmulationError.stateSaveFailed }
        let size = px_libretro_state_size(h)
        guard size > 0 else { throw EmulationError.stateSaveFailed }
        var data = Data(count: size)
        let ok = data.withUnsafeMutableBytes { buf -> Bool in
            guard let ptr = buf.bindMemory(to: UInt8.self).baseAddress else { return false }
            return px_libretro_save_state(h, ptr, size)
        }
        guard ok else { throw EmulationError.stateSaveFailed }
        return data
    }

    public func loadState(_ data: Data) throws {
        guard let h = handle else { throw EmulationError.stateLoadFailed("Core shut down") }
        let ok = data.withUnsafeBytes { buf -> Bool in
            guard let ptr = buf.bindMemory(to: UInt8.self).baseAddress else { return false }
            return px_libretro_load_state(h, ptr, data.count)
        }
        if !ok {
            throw EmulationError.stateLoadFailed("External core rejected save state.")
        }
    }

    public func exportBatteryRAM() -> Data? {
        guard let h = handle else { return nil }
        let size = px_libretro_sram_size(h)
        guard size > 0, let ptr = px_libretro_sram_data(h) else { return nil }
        return Data(bytes: ptr, count: size)
    }

    public func importBatteryRAM(_ data: Data) {
        guard let h = handle, !data.isEmpty else { return }
        data.withUnsafeBytes { buf in
            if let ptr = buf.bindMemory(to: UInt8.self).baseAddress {
                _ = px_libretro_load_sram(h, ptr, data.count)
            }
        }
        snapshotSRAMDigest()
    }

    public var isBatteryRAMDirty: Bool {
        guard let current = exportBatteryRAM(), !current.isEmpty else { return false }
        let digest = SHA256.hash(data: current)
        return digest != lastSavedSRAMDigest
    }

    public func clearBatteryRAMDirty() {
        snapshotSRAMDigest()
    }

    public func shutdown() {
        if let h = handle {
            px_libretro_destroy(h)
            handle = nil
        }
    }

    private func snapshotSRAMDigest() {
        if let data = exportBatteryRAM(), !data.isEmpty {
            lastSavedSRAMDigest = SHA256.hash(data: data)
        } else {
            lastSavedSRAMDigest = nil
        }
    }

    private func refreshInfo() {
        guard let h = handle else { return }
        var info = px_libretro_info_t()
        px_libretro_get_info(h, &info)
        let name = withUnsafePointer(to: &info.library_name) {
            $0.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: info.library_name)) {
                String(cString: $0)
            }
        }
        if !name.isEmpty { displayName = name }
        if info.video_width > 0 { videoWidth = Int(info.video_width) }
        if info.video_height > 0 { videoHeight = Int(info.video_height) }
        if info.fps > 1.0 { targetFPS = info.fps }
        if info.sample_rate > 1000.0 { sampleRate = info.sample_rate }
        if info.aspect_ratio > 0.1 { aspectRatio = info.aspect_ratio }
    }
}
