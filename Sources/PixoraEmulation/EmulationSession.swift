import Foundation
import Combine
import os
import PixoraCore
import PixoraCCores

public enum SessionState: Equatable, Sendable {
    case idle
    case running
    case paused
    case failed(String)

    public var isActive: Bool {
        switch self {
        case .running, .paused: return true
        default: return false
        }
    }
}

public struct PerformanceTelemetry: Sendable, Equatable {
    public var fps: Double = 0
    public var frameTimeMs: Double = 0
    public var emulatedFPS: Double = 0
    public var audioBufferPercent: Int = 0
    public var rewindSecondsAvailable: Double = 0

    public init() {}
}

/// Lock-protected box holding the active core and rewind history for safe cross-thread access.
private final class CoreBox: @unchecked Sendable {
    private let lock = NSLock()
    private var core: (any EmulatorCore)?
    private let rewindBuffer = RewindBuffer()

    func withCore<T>(_ body: ((any EmulatorCore)?, RewindBuffer) throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body(core, rewindBuffer)
    }

    func replaceCore(_ newCore: (any EmulatorCore)?) {
        lock.lock()
        core?.shutdown()
        core = newCore
        rewindBuffer.clear()
        lock.unlock()
    }

    func clearRewind() {
        lock.lock()
        rewindBuffer.clear()
        lock.unlock()
    }
}

/// Thread-safe shared runtime flags & controller inputs between MainActor UI and emulation thread.
private final class EmulationRuntimeState: @unchecked Sendable {
    private var lock = os_unfair_lock()
    private var _running: Bool = false
    private var _paused: Bool = false
    private var _fastForwardMultiplier: Int = 1
    private var _rewinding: Bool = false
    private var splitDS = false
    private var _inputs = Array(repeating: ControllerState(), count: 4)
    private var _analogs = Array(repeating: AnalogStickState.zero, count: 4)
    private var _pointer: TouchPointerState = .released

    func setLifecycle(running: Bool, paused: Bool) {
        os_unfair_lock_lock(&lock)
        _running = running
        _paused = paused
        os_unfair_lock_unlock(&lock)
    }

    func snapshotLifecycle() -> (running: Bool, paused: Bool, ff: Int, rewinding: Bool) {
        os_unfair_lock_lock(&lock)
        let r = (_running, _paused, _fastForwardMultiplier, _rewinding)
        os_unfair_lock_unlock(&lock)
        return r
    }

    func setFastForward(_ multiplier: Int) {
        os_unfair_lock_lock(&lock)
        _fastForwardMultiplier = max(1, min(multiplier, 8))
        os_unfair_lock_unlock(&lock)
    }

    func setRewinding(_ rewinding: Bool) {
        os_unfair_lock_lock(&lock)
        _rewinding = rewinding
        os_unfair_lock_unlock(&lock)
    }

    func setInput(_ state: ControllerState, player: Int) {
        guard (0..<4).contains(player) else { return }
        os_unfair_lock_lock(&lock)
        _inputs[player] = state
        os_unfair_lock_unlock(&lock)
    }

    func setAnalog(_ state: AnalogStickState, player: Int) {
        guard (0..<4).contains(player) else { return }
        os_unfair_lock_lock(&lock)
        _analogs[player] = state
        os_unfair_lock_unlock(&lock)
    }

    func setPointer(_ state: TouchPointerState) {
        os_unfair_lock_lock(&lock)
        _pointer = state
        os_unfair_lock_unlock(&lock)
    }

    func setSplitDS(_ enabled: Bool) {
        os_unfair_lock_lock(&lock)
        splitDS = enabled
        _pointer = .released
        os_unfair_lock_unlock(&lock)
    }

    func readInputs() -> (buttons: [ControllerState], sticks: [AnalogStickState], pointer: TouchPointerState, split: Bool) {
        os_unfair_lock_lock(&lock)
        let res = (_inputs, _analogs, _pointer, splitDS)
        os_unfair_lock_unlock(&lock)
        return res
    }
}

/// Coordinates active game emulation, Mach real-time frame pacing, save states, battery RAM, and rewind.
@MainActor
public final class EmulationSession: ObservableObject {
    @Published public private(set) var state: SessionState = .idle
    @Published public private(set) var externalDisplayConnected = false
    public var splitsDSDisplay: Bool { externalDisplayConnected && activeGame?.system == .nds }

    public func externalDisplayChanged(_ connected: Bool) {
        guard externalDisplayConnected != connected else { return }
        externalDisplayConnected = connected
        runtime.setSplitDS(splitsDSDisplay)
        applyDSScreenLayout(effectiveDSScreenLayout)
    }

    @Published public private(set) var activeGame: GameEntry?
    @Published public private(set) var activeCoreID: String?
    @Published public private(set) var activeCoreName: String?
    @Published public private(set) var sampleRate: Double = 44100.0
    @Published public private(set) var isFastForwarding: Bool = false
    @Published public private(set) var isRewinding: Bool = false
    @Published public private(set) var discs: (count: Int, index: Int) = (0, 0)
    @Published public private(set) var telemetry = PerformanceTelemetry()
    @Published public var statusToast: String?

    public nonisolated let frameExchange = FrameExchange()

    /// Lock-free C11 SPSC audio ring buffer consumed directly by AudioOutputEngine's render block.
    public nonisolated let audioRingPointer: OpaquePointer?

    private let paths: PixoraPaths
    private let store: LibraryStore
    private let saveManager: SaveManager
    private let cheatStore: CheatStore
    private let registry: CoreRegistry
    private let settings: AppSettings

    private nonisolated let runtime = EmulationRuntimeState()
    private nonisolated let coreBox = CoreBox()

    private var workerThread: Thread?
    private var sessionStartedAt: Date?
    private var toastClearTask: Task<Void, Never>?

    public init(
        paths: PixoraPaths,
        store: LibraryStore,
        saveManager: SaveManager,
        cheatStore: CheatStore,
        registry: CoreRegistry,
        settings: AppSettings
    ) {
        self.paths = paths
        self.store = store
        self.saveManager = saveManager
        self.cheatStore = cheatStore
        self.registry = registry
        self.settings = settings
        self.audioRingPointer = px_ring_create(16384)
    }

    deinit {
        runtime.setLifecycle(running: false, paused: false)
        coreBox.replaceCore(nil)
        if let ring = audioRingPointer {
            px_ring_destroy(ring)
        }
    }

    // MARK: - Lifecycle

    public func loadAndStart(game: GameEntry, resumeRecord: SaveStateRecord? = nil,
                             restoredBattery: Data? = nil) async throws {
        await stop(autoSave: activeGame != nil && settings.autoSaveOnExit)

        let romURL = paths.romURL(for: game)
        guard FileManager.default.fileExists(atPath: romURL.path) else {
            let err = EmulationError.romFileMissing(romURL.lastPathComponent)
            state = .failed(err.localizedDescription)
            throw err
        }

        let romData = try Data(contentsOf: romURL, options: .mappedIfSafe)
        let newCore = try registry.makeCore(for: game, restoring: resumeRecord?.coreID)
        let effectiveDMGPalette = game.overrides?.dmgPalette ?? settings.dmgPalette
        let effectiveDSLayout = game.overrides?.dsScreenLayout ?? settings.dsScreenLayout
        if game.system == .gb {
            newCore.setOption(key: "gambatte_gb_colorization", value: "internal")
            newCore.setOption(key: "gambatte_gb_internal_palette", value: effectiveDMGPalette.gambattePaletteName)
        } else if game.system == .nds {
            newCore.setOption(key: "melonds_screen_layout", value: effectiveDSLayout.melondsOptionValue)
        }
        try newCore.loadROM(url: romURL, data: romData)

        // Restore in-game Battery RAM (.sav) and active Cheat Codes before starting
        if let restoredBattery {
            guard newCore.exportBatteryRAM()?.count == restoredBattery.count else {
                throw EmulationError.stateLoadFailed("This core uses a different cartridge save size.")
            }
            newCore.importBatteryRAM(restoredBattery)
            try await saveManager.saveBatterySave(restoredBattery, for: game)
        } else if let sram = await saveManager.loadBatterySave(for: game) {
            newCore.importBatteryRAM(sram)
        }
        let autoLoad = game.overrides?.autoLoadOnLaunch ?? settings.autoLoadOnLaunch
        let candidates: [SaveStateRecord]
        if let resumeRecord {
            candidates = [resumeRecord]
        } else if autoLoad && restoredBattery == nil {
            let compatible = await saveManager.listSaveStates(for: game.id).filter { $0.coreID == newCore.coreID }
            candidates = compatible.filter(\.isAutoSave) + compatible.filter { !$0.isAutoSave }
        } else {
            candidates = []
        }
        // Complete restoration before publishing the core or starting its worker.
        for (index, record) in candidates.enumerated() {
            do {
                let raw = try await saveManager.loadState(record: record, expectedGame: game, expectedCoreID: newCore.coreID)
                try newCore.loadState(raw)
                showToast("Resumed \(record.label)")
                break
            } catch {
                if index == candidates.count - 1 {
                    throw EmulationError.stateLoadFailed("\(record.label): \(error.localizedDescription)")
                }
            }
        }
        let activeCheats = await cheatStore.enabledCheats(for: game.id)
        newCore.applyCheats(activeCheats)

        if let ring = audioRingPointer {
            px_ring_clear(ring)
        }
        frameExchange.clear()
        coreBox.replaceCore(newCore)

        self.lastCheckpointFrame = nil
        self.activeGame = game
        runtime.setSplitDS(splitsDSDisplay)
        if game.system == .nds { applyDSScreenLayout(effectiveDSScreenLayout) }
        self.activeCoreID = newCore.coreID
        self.discs = newCore.discs
        self.activeCoreName = newCore.displayName
        self.sampleRate = newCore.sampleRate
        self.sessionStartedAt = Date()
        self.isFastForwarding = false
        self.isRewinding = false

        // Render initial frame so screen isn't blank
        coreBox.withCore { activeCore, _ in
            guard let activeCore else { return }
            activeCore.stepFrame(audioRing: nil)
            activeCore.withFramebuffer { [frameExchange] ptr, w, h in
                frameExchange.publish(source: ptr, width: w, height: h, aspectRatio: activeCore.aspectRatio)
            }
        }

        runtime.setFastForward(1)
        runtime.setRewinding(false)
        runtime.setLifecycle(running: true, paused: false)
        state = .running
        launchEmulationThread()
    }

    public func pause() {
        guard state == .running else { return }
        runtime.setLifecycle(running: true, paused: true)
        state = .paused
        Task { await persistBatteryRAMIfDirty() }
    }

    public func resume() {
        guard state == .paused else { return }
        if let ring = audioRingPointer { px_ring_clear(ring) }
        runtime.setLifecycle(running: true, paused: false)
        state = .running
    }

    public func togglePause() {
        if state == .running { pause() }
        else if state == .paused { resume() }
    }

    public func reset() {
        guard state.isActive else { return }
        coreBox.withCore { activeCore, rewind in
            activeCore?.reset()
            rewind.clear()
        }
        if let ring = audioRingPointer { px_ring_clear(ring) }
        showToast("Console Reset")
    }

    public func stop(autoSave: Bool? = nil) async {
        guard activeGame != nil else { return }

        runtime.setLifecycle(running: false, paused: false)
        if let thread = workerThread {
            while !thread.isFinished {
                try? await Task.sleep(nanoseconds: 5_000_000)
            }
        }
        workerThread = nil
        if autoSave ?? settings.autoSaveOnExit {
            await saveAutomaticCheckpoint()
        }
        await persistBatteryRAMIfDirty()

        if let game = activeGame, let started = sessionStartedAt {
            let elapsed = Date().timeIntervalSince(started)
            _ = try? await store.recordPlaySession(id: game.id, durationSeconds: elapsed)
        }

        coreBox.replaceCore(nil)
        if let ring = audioRingPointer { px_ring_clear(ring) }
        frameExchange.clear()

        activeGame = nil
        activeCoreID = nil
        discs = (0, 0)
        activeCoreName = nil
        sessionStartedAt = nil
        isFastForwarding = false
        isRewinding = false
        telemetry = PerformanceTelemetry()
        state = .idle
    }

    // MARK: - Controls & Speed

    public nonisolated func setInput(_ input: ControllerState, player: Int = 0) {
        runtime.setInput(input, player: player)
    }

    public nonisolated func setAnalog(_ analog: AnalogStickState, player: Int = 0) {
        runtime.setAnalog(analog, player: player)
    }

    public nonisolated func setPointer(_ pointer: TouchPointerState) {
        runtime.setPointer(pointer)
    }

    public var effectiveVideoFilter: VideoFilter {
        activeGame?.overrides?.videoFilter ?? settings.videoFilter
    }

    public var effectiveAspectMode: AspectMode {
        activeGame?.overrides?.aspectMode ?? settings.aspectMode
    }

    public var effectiveDSScreenLayout: DSScreenLayout {
        activeGame?.overrides?.dsScreenLayout ?? settings.dsScreenLayout
    }

    public var effectiveFastForwardMultiplier: Int {
        activeGame?.overrides?.fastForwardMultiplier ?? settings.fastForwardMultiplier
    }

    public func setFastForward(_ enabled: Bool) {
        isFastForwarding = enabled
        runtime.setFastForward(enabled ? effectiveFastForwardMultiplier : 1)
        coreBox.withCore { activeCore, _ in
            activeCore?.setFastForwardHint(enabled)
        }
    }

    public func toggleFastForward() {
        setFastForward(!isFastForwarding)
    }

    public func setRewinding(_ enabled: Bool) {
        guard settings.rewindEnabled || !enabled else { return }
        isRewinding = enabled
        runtime.setRewinding(enabled)
        if enabled, let ring = audioRingPointer {
            px_ring_clear(ring)
        }
    }

    public func applyDMGPalette(_ palette: DMGPalette) {
        guard activeGame?.system == .gb else { return }
        coreBox.withCore { activeCore, _ in
            activeCore?.setOption(key: "gambatte_gb_colorization", value: "internal")
            activeCore?.setOption(key: "gambatte_gb_internal_palette", value: palette.gambattePaletteName)
        }
    }

    public func applyDSScreenLayout(_ layout: DSScreenLayout) {
        guard activeGame?.system == .nds else { return }
        coreBox.withCore { activeCore, _ in
            let mode = splitsDSDisplay ? DSScreenLayout.topBottom : (activeGame?.overrides?.dsScreenLayout ?? layout)
            activeCore?.setOption(key: "melonds_screen_layout", value: mode.melondsOptionValue)
        }
    }

    public func selectDisc(_ index: Int) {
        guard state == .paused else { return }
        let changed = coreBox.withCore { core, rewind in
            guard let core, core.selectDisc(index) else { return false }
            rewind.clear()
            return true
        }
        discs = coreBox.withCore { core, _ in core?.discs ?? (0, 0) }
        showToast(changed ? "Inserted Disc \(index + 1)" : "Could not insert Disc \(index + 1)")
    }

    public func reloadCheats() async {
        guard let game = activeGame else { return }
        let cheats = await cheatStore.enabledCheats(for: game.id)
        coreBox.withCore { activeCore, _ in
            activeCore?.applyCheats(cheats)
        }
        showToast(cheats.isEmpty ? "Cheats Disabled" : "Applied \(cheats.count) Cheat(s)")
    }

    @discardableResult
    public func saveScreenshotToDisk() -> URL? {
        guard let game = activeGame, let png = captureScreenshotPNG() else { return nil }
        try? paths.ensureDirectoriesExist()
        let stamp = Int(Date().timeIntervalSince1970)
        let safeTitle = game.title.replacingOccurrences(of: "/", with: "_").prefix(32)
        let dest = paths.screenshotsDirectory.appendingPathComponent("\(safeTitle)_\(stamp).png")
        do {
            try png.write(to: dest, options: .atomic)
            showToast("Screenshot Saved")
            return dest
        } catch {
            return nil
        }
    }

    // MARK: - Save States & Battery RAM

    @discardableResult
    public func quickSave() async throws -> SaveStateRecord {
        let rec = try await saveState(slot: SaveStateRecord.quickSaveSlot, label: "Quick Save")
        showToast("Quick Saved")
        return rec
    }

    public func quickLoad() async throws {
        guard let game = activeGame else { throw EmulationError.sessionNotActive }
        let states = await saveManager.listSaveStates(for: game.id)
        guard let record = states.first(where: \.isQuickSave) ?? states.first else {
            throw SaveManagerError.stateFileMissing
        }
        try await loadState(record)
        showToast("Loaded \(record.label)")
    }

    @discardableResult
    public func saveState(slot: Int, label: String? = nil) async throws -> SaveStateRecord {
        guard let game = activeGame else { throw EmulationError.sessionNotActive }
        let (coreID, rawState, snapshot): (String, Data, FramebufferSnapshot?) = try coreBox.withCore { activeCore, _ in
            guard let activeCore else { throw EmulationError.sessionNotActive }
            let raw = try activeCore.saveState()
            let snap = activeCore.captureSnapshot() ?? frameExchange.captureSnapshot()
            return (activeCore.coreID, raw, snap)
        }

        let thumbPNG = snapshot?.encodePNG()
        return try await saveManager.saveState(
            game: game,
            slot: slot,
            label: label,
            coreID: coreID,
            rawState: rawState,
            thumbnailPNG: thumbPNG
        )
    }

    public func loadState(_ record: SaveStateRecord) async throws {
        guard let game = activeGame, let coreID = activeCoreID else {
            throw EmulationError.sessionNotActive
        }
        let rawState = try await saveManager.loadState(record: record, expectedGame: game, expectedCoreID: coreID)

        try coreBox.withCore { activeCore, _ in
            guard let activeCore else { throw EmulationError.sessionNotActive }
            try activeCore.loadState(rawState)
            activeCore.withFramebuffer { [frameExchange] ptr, w, h in
                frameExchange.publish(source: ptr, width: w, height: h, aspectRatio: activeCore.aspectRatio)
            }
        }

        if let ring = audioRingPointer { px_ring_clear(ring) }
        discs = coreBox.withCore { core, _ in core?.discs ?? (0, 0) }
        let cheats = await cheatStore.enabledCheats(for: game.id)
        if !cheats.isEmpty {
            coreBox.withCore { activeCore, _ in activeCore?.applyCheats(cheats) }
        }
        showToast("Loaded \(record.label)")
    }

    public func persistBatteryRAMIfDirty() async {
        guard let game = activeGame else { return }
        let dirtyData: Data? = coreBox.withCore { activeCore, _ in
            guard let activeCore, activeCore.isBatteryRAMDirty else { return nil }
            return activeCore.exportBatteryRAM()
        }

        if let data = dirtyData, !data.isEmpty {
            do {
                try await saveManager.saveBatterySave(data, for: game)
                guard activeGame?.id == game.id else { return }
                coreBox.withCore { activeCore, _ in
                    if activeCore?.exportBatteryRAM() == data { activeCore?.clearBatteryRAMDirty() }
                }
            } catch {
                showToast("Battery save failed: \(error.localizedDescription)")
            }
        }
    }

    public func captureScreenshotPNG() -> Data? {
        frameExchange.captureSnapshot()?.encodePNG()
    }

    public func handleAppBackgrounded() async {
        guard state.isActive else { return }
        pause()
        await persistBatteryRAMIfDirty()
        if settings.autoSaveOnExit { await saveAutomaticCheckpoint() }
    }

    private var lastCheckpointFrame: UInt64?
    private var writingCheckpoint: Task<Void, Never>?

    private func saveAutomaticCheckpoint() async {
        if let writingCheckpoint { await writingCheckpoint.value }
        let frame = frameExchange.consumeIfUpdated(lastSequence: 0) { _, _, _, _ in }
        guard frame != lastCheckpointFrame else { return }
        let write = Task {
            do {
                _ = try await saveState(slot: SaveStateRecord.autoSaveSlot, label: "Auto Save")
                lastCheckpointFrame = frame
            } catch {
                showToast("Auto save failed: \(error.localizedDescription)")
            }
            writingCheckpoint = nil
        }
        writingCheckpoint = write
        await write.value
    }

    private func showToast(_ message: String) {
        statusToast = message
        toastClearTask?.cancel()
        toastClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if !Task.isCancelled {
                self?.statusToast = nil
            }
        }
    }

    // MARK: - Real-Time Emulation Loop

    private func launchEmulationThread() {
        let runtime = self.runtime
        let coreBox = self.coreBox
        let frameExchange = self.frameExchange
        let ringPtr = self.audioRingPointer

        let rewindEnabled = settings.rewindEnabled
        let thread = Thread { [weak self] in
            let targetFPS: Double = coreBox.withCore { c, _ in c?.targetFPS ?? 60.0 }
            let baseFrameDuration = 1.0 / max(targetFPS, 30.0)
            RealTimeClock.promoteCurrentThread(periodSeconds: baseFrameDuration)

            var nextFrameTime = RealTimeClock.nowSeconds
            var framesSinceTelemetry = 0
            var emulatedSinceTelemetry = 0
            var telemetryStart = nextFrameTime
            var totalWorkSeconds = 0.0
            var frameCounter: UInt64 = 0
            var sramFlushCounter: UInt64 = 0

            while true {
                let lc = runtime.snapshotLifecycle()
                if !lc.running { break }

                if lc.paused {
                    Thread.sleep(forTimeInterval: 0.015)
                    nextFrameTime = RealTimeClock.nowSeconds
                    telemetryStart = nextFrameTime
                    framesSinceTelemetry = 0
                    emulatedSinceTelemetry = 0
                    totalWorkSeconds = 0
                    continue
                }

                let workStart = RealTimeClock.nowSeconds
                let inputs = runtime.readInputs()

                let rewindCount: Int = coreBox.withCore { activeCore, rewind in
                    guard let activeCore else { return 0 }
                    if lc.rewinding {
                        if frameCounter % 3 == 0, let prev = rewind.popLatest() {
                            try? activeCore.loadState(prev)
                            activeCore.withFramebuffer { ptr, w, h in
                                frameExchange.publish(source: ptr, width: w, height: h, aspectRatio: activeCore.aspectRatio)
                            }
                        }
                    } else {
                        for player in inputs.buttons.indices {
                            var buttons = inputs.buttons[player]
                            if inputs.split { buttons.set(.r2, pressed: false) } // Keep the touch panel on the phone.
                            activeCore.setInput(buttons, player: player)
                            activeCore.setAnalog(inputs.sticks[player], player: player)
                        }
                        activeCore.setPointer(inputs.pointer)

                        let steps = lc.ff
                        activeCore.stepFrames(steps, audioRing: ringPtr)
                        emulatedSinceTelemetry += steps

                        activeCore.withFramebuffer { ptr, w, h in
                            frameExchange.publish(source: ptr, width: w, height: h, aspectRatio: activeCore.aspectRatio)
                        }

                        if rewindEnabled, frameCounter % 15 == 0, let st = try? activeCore.saveState() {
                            rewind.push(st)
                        }
                    }
                    return rewind.count
                }

                let workEnd = RealTimeClock.nowSeconds
                totalWorkSeconds += (workEnd - workStart)
                framesSinceTelemetry += 1
                frameCounter &+= 1
                sramFlushCounter &+= 1

                if sramFlushCounter >= 300 {
                    sramFlushCounter = 0
                    Task { @MainActor [weak self] in
                        await self?.persistBatteryRAMIfDirty()
                    }
                }

                let telemetryElapsed = workEnd - telemetryStart
                if telemetryElapsed >= 0.5 {
                    let fps = Double(framesSinceTelemetry) / telemetryElapsed
                    let avgMs = (totalWorkSeconds / Double(max(1, framesSinceTelemetry))) * 1000.0
                    let audioPct: Int = {
                        guard let ring = ringPtr else { return 0 }
                        let avail = Int(px_ring_available_read(ring))
                        return min(100, (avail * 100) / 16384)
                    }()
                    let rewindSecs = Double(rewindCount) * (15.0 / targetFPS)

                    var snapshot = PerformanceTelemetry()
                    snapshot.fps = fps
                    snapshot.emulatedFPS = Double(emulatedSinceTelemetry) / telemetryElapsed
                    snapshot.frameTimeMs = avgMs
                    snapshot.audioBufferPercent = audioPct
                    snapshot.rewindSecondsAvailable = rewindSecs

                    Task { @MainActor [weak self] in
                        self?.telemetry = snapshot
                    }
                    telemetryStart = workEnd
                    framesSinceTelemetry = 0
                    emulatedSinceTelemetry = 0
                    totalWorkSeconds = 0
                }

                nextFrameTime += baseFrameDuration
                let now = RealTimeClock.nowSeconds
                if nextFrameTime < now - (baseFrameDuration * 3.0) {
                    nextFrameTime = now
                } else if nextFrameTime > now {
                    RealTimeClock.waitUntil(nextFrameTime)
                }
            }
        }
        thread.name = "com.pixora.emulation.loop"
        thread.qualityOfService = .userInteractive
        self.workerThread = thread
        thread.start()
    }
}
