import Foundation
import CryptoKit
import PixoraCore
import PixoraCCores

/// Dynamic Libretro C ABI core bridge powering Pixora's bundled zero-config production cores
/// (FCEUmm, Gambatte, VBA-Next, Snes9x, Genesis Plus GX, Beetle PCE Fast) and user-added cores.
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
            throw EmulationError.coreLoadFailed("Missing binary path for core '\(descriptor.id)'.")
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
            throw EmulationError.coreLoadFailed("Failed to allocate emulation core host.")
        }

        // Pre-seed optimal zero-config defaults before retro_init queries variables
        Self.applyDefaultOptions(for: system, host: host)

        var errBuf = [CChar](repeating: 0, count: 512)
        let loaded = binaryURL.path.withCString { pathPtr in
            px_libretro_load_core(host, pathPtr, &errBuf, errBuf.count)
        }
        guard loaded else {
            px_libretro_destroy(host)
            let msg = String(cString: errBuf)
            throw EmulationError.coreLoadFailed(msg.isEmpty ? "Unknown dynamic loader error." : msg)
        }

        self.handle = host
        refreshInfo()
    }

    deinit {
        shutdown()
    }

    private static func applyDefaultOptions(for system: ConsoleSystem, host: OpaquePointer) {
        let setOpt: (String, String) -> Void = { k, v in
            k.withCString { kp in v.withCString { vp in px_libretro_set_option(host, kp, vp) } }
        }
        switch system {
        case .gb:
            setOpt("gambatte_gb_colorization", "internal")
            setOpt("gambatte_gb_internal_palette", DMGPalette.classicDMG.gambattePaletteName)
        case .gbc:
            setOpt("gambatte_gb_colorization", "auto")
            setOpt("gambatte_gbc_color_correction", "GBC only")
        case .gba:
            setOpt("vbanext_bios", "disabled") // Built-in HLE BIOS: zero config required
            setOpt("mgba_use_bios", "OFF")
        case .nds:
            setOpt("melonds_boot_directly", "enabled") // Built-in FreeBIOS: zero BIOS files required
            setOpt("melonds_touch_mode", "Touch")
            setOpt("melonds_screen_layout", DSScreenLayout.topBottom.melondsOptionValue)
            setOpt("melonds_mic_input", "Blow Noise")
            setOpt("melonds_threaded_renderer", "enabled")
        case .n64:
            setOpt("parallel-n64-gfxplugin", "angrylion")
            setOpt("parallel-n64-rspplugin", "cxd4")
            setOpt("parallel-n64-cpucore", "cached_interpreter")
            setOpt("parallel-n64-angrylion-multithread", "all threads")
        case .ps1:
            setOpt("pcsx_rearmed_bios", "auto") // Built-in HLE BIOS fallback
            setOpt("pcsx_rearmed_pad1type", "analog")
            setOpt("pcsx_rearmed_dithering", "enabled")
        case .genesis:
            setOpt("genesis_plus_gx_system_hw", "auto")
            setOpt("genesis_plus_gx_ym2413", "auto")
        case .nes:
            setOpt("fceumm_nospritelimit", "enabled")
        default:
            break
        }
    }

    public func loadROM(url: URL, data: Data) throws {
        guard let h = handle else { throw EmulationError.coreLoadFailed("Core is shut down.") }
        let ok = url.path.withCString { pathPtr in
            data.withUnsafeBytes { buf -> Bool in
                guard let ptr = buf.bindMemory(to: UInt8.self).baseAddress else { return false }
                return px_libretro_load_game(h, pathPtr, ptr, data.count)
            }
        }
        if !ok {
            throw EmulationError.romLoadFailed("Core '\(displayName)' rejected ROM \(url.lastPathComponent).")
        }
        if system == .genesis {
            // Enable 6-button Mega Drive gamepad on Player 1 & 2 (RETRO_DEVICE_JOYPAD = 1, 6-btn subtype 513 in GPGX)
            px_libretro_set_controller_device(h, 0, 513)
            px_libretro_set_controller_device(h, 1, 513)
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

    public func setAnalog(_ state: AnalogStickState, player: Int) {
        guard let h = handle else { return }
        px_libretro_set_analog(h, Int32(player), state.lx, state.ly, state.rx, state.ry)
    }

    public func setPointer(_ state: TouchPointerState) {
        guard let h = handle else { return }
        px_libretro_set_pointer(h, state.x, state.y, state.isPressed)
    }

    public var discs: (count: Int, index: Int) {
        var index: UInt32 = 0
        let count = px_libretro_disc_info(handle, &index)
        return (Int(count), Int(index))
    }

    public func selectDisc(_ index: Int) -> Bool {
        guard let number = UInt32(exactly: index) else { return false }
        return px_libretro_select_disc(handle, number)
    }

    public func stepFrame(audioRing: OpaquePointer?) {
        stepFrames(1, audioRing: audioRing)
    }

    public func stepFrames(_ count: Int, audioRing: OpaquePointer?) {
        guard let h = handle, let steps = UInt32(exactly: count), steps > 0 else { return }
        px_libretro_step_frames(h, steps, audioRing)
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
            throw EmulationError.stateLoadFailed("Core rejected save state.")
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

    public func applyCheats(_ cheats: [CheatCode]) {
        guard let h = handle else { return }
        px_libretro_cheat_reset(h)
        for (idx, cheat) in cheats.enumerated() where cheat.isEnabled {
            let normalized = cheat.code
                .replacingOccurrences(of: "\n", with: "+")
                .replacingOccurrences(of: " ", with: "+")
            normalized.withCString { cStr in
                px_libretro_cheat_set(h, UInt32(idx), true, cStr)
            }
        }
    }

    public func setOption(key: String, value: String) {
        guard let h = handle else { return }
        key.withCString { kp in
            value.withCString { vp in
                px_libretro_set_option(h, kp, vp)
            }
        }
    }

    public func setFastForwardHint(_ enabled: Bool) {
        guard let h = handle else { return }
        px_libretro_set_fast_forward(h, enabled)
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
        let name = withUnsafeBytes(of: info.library_name) {
            String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        if !name.isEmpty { displayName = name }
        if info.video_width > 0 { videoWidth = Int(info.video_width) }
        if info.video_height > 0 { videoHeight = Int(info.video_height) }
        if info.fps > 1.0 { targetFPS = info.fps }
        if info.sample_rate > 1000.0 { sampleRate = info.sample_rate }
        if info.aspect_ratio > 0.1 { aspectRatio = info.aspect_ratio }
    }
}
