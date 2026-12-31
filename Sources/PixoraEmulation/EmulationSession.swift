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
    private var _inputs: [UInt32] = [0, 0]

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
        _fastForwardMultiplier = max(1, min(multiplier, 4))
        os_unfair_lock_unlock(&lock)
    }

    func setRewinding(_ rewinding: Bool) {
        os_unfair_lock_lock(&lock)
        _rewinding = rewinding
        os_unfair_lock_unlock(&lock)
    }

    func setInput(_ state: ControllerState, player: Int) {
        guard player == 0 || player == 1 else { return }
        os_unfair_lock_lock(&lock)
        _inputs[player] = state.rawValue
        os_unfair_lock_unlock(&lock)
    }

    func readInputs() -> (UInt32, UInt32) {
        os_unfair_lock_lock(&lock)
        let pair = (_inputs[0], _inputs[1])
        os_unfair_lock_unlock(&lock)
        return pair
    }
}

/// Coordinates active game emulation, Mach real-time frame pacing, save states, battery RAM, and rewind.
@MainActor
public final class EmulationSession: ObservableObject {
    @Published public private(set) var state: SessionState = .idle
    @Published public private(set) var activeGame: GameEntry?
    @Published public private(set) var activeCoreID: String?
    @Published public private(set) var activeCoreName: String?
    @Published public private(set) var sampleRate: Double = 44100.0
    @Published public private(set) var isFastForwarding: Bool = false
    @Published public private(set) var isRewinding: Bool = false
    @Published public private(set) var telemetry = PerformanceTelemetry()
    @Published public var statusToast: String?

    public nonisolated let frameExchange = FrameExchange()

    /// Lock-free C11 SPSC audio ring buffer consumed directly by AudioOutputEngine's render block.
    public nonisolated let audioRingPointer: OpaquePointer?

    private let paths: PixoraPaths
    private let store: LibraryStore
    private let saveManager: SaveManager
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
        registry: CoreRegistry,
        settings: AppSettings
    ) {
        self.paths = paths
        self.store = store
        self.saveManager = saveManager
        self.registry = registry
        self.settings = settings
        self.audioRingPointer = px_ring_create(8192)
    }

    deinit {
        runtime.setLifecycle(running: false, paused: false)
        coreBox.replaceCore(nil)
        if let ring = audioRingPointer {
            px_ring_destroy(ring)
        }
    }

    // MARK: - Lifecycle

    public func loadAndStart(game: GameEntry, resumeRecord: SaveStateRecord? = nil) async throws {
        await stop(autoSave: activeGame != nil && settings.autoSaveOnExit)

        let romURL = paths.romURL(for: game)
        guard FileManager.default.fileExists(atPath: romURL.path) else {
            let err = EmulationError.romFileMissing(romURL.lastPathComponent)
            state = .failed(err.localizedDescription)
            throw err
        }

        let romData = try Data(contentsOf: romURL)
        let newCore = try registry.makeCore(for: game)
        try newCore.loadROM(url: romURL, data: romData)

        // Restore in-game Battery RAM (.sav) before starting
        if let sram = await saveManager.loadBatterySave(for: game) {
            newCore.importBatteryRAM(sram)
        }

        if let ring = audioRingPointer {
            px_ring_clear(ring)
        }
        frameExchange.clear()
        coreBox.replaceCore(newCore)

        self.activeGame = game
        self.activeCoreID = newCore.coreID
        self.activeCoreName = newCore.displayName
        self.sampleRate = newCore.sampleRate
        self.sessionStartedAt = Date()
        self.isFastForwarding = false
        self.isRewinding = false

        // Optional save state load (explicit resume record or auto-load setting)
        let targetState: SaveStateRecord?
        if let resumeRecord {
            targetState = resumeRecord
        } else if settings.autoLoadOnLaunch {
            let states = await saveManager.listSaveStates(for: game.id)
            targetState = states.first(where: { $0.isAutoSave && $0.coreID == newCore.coreID })
                ?? states.first(where: { $0.coreID == newCore.coreID })
        } else {
            targetState = nil
        }

        if let record = targetState {
            do {
                let raw = try await saveManager.loadState(record: record, expectedGame: game, expectedCoreID: newCore.coreID)
                try coreBox.withCore { activeCore, _ in
                    try activeCore?.loadState(raw)
                }
                showToast("Resumed \(record.label)")
            } catch {
                showToast("Started fresh")
            }
        }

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

        let shouldAutoSave = autoSave ?? settings.autoSaveOnExit
        if shouldAutoSave {
            _ = try? await saveState(slot: SaveStateRecord.autoSaveSlot, label: "Auto Save")
        }
        await persistBatteryRAMIfDirty()

        runtime.setLifecycle(running: false, paused: false)
        if let thread = workerThread {
            let deadline = Date().addingTimeInterval(0.35)
            while !thread.isFinished && Date() < deadline {
                try? await Task.sleep(nanoseconds: 5_000_000)
            }
        }
        workerThread = nil

        if let game = activeGame, let started = sessionStartedAt {
            let elapsed = Date().timeIntervalSince(started)
            _ = try? await store.recordPlaySession(id: game.id, durationSeconds: elapsed)
        }

        coreBox.replaceCore(nil)
        if let ring = audioRingPointer { px_ring_clear(ring) }
        frameExchange.clear()

        activeGame = nil
        activeCoreID = nil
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

    public func setFastForward(_ enabled: Bool) {
        isFastForwarding = enabled
        runtime.setFastForward(enabled ? settings.fastForwardMultiplier : 1)
    }

    public func toggleFastForward() {
        setFastForward(!isFastForwarding)
    }

    public func setRewinding(_ enabled: Bool) {
        isRewinding = enabled
        runtime.setRewinding(enabled)
        if enabled, let ring = audioRingPointer {
            px_ring_clear(ring)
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
        showToast("Loaded \(record.label)")
    }

    public func persistBatteryRAMIfDirty() async {
        guard let game = activeGame else { return }
        let dirtyData: Data? = coreBox.withCore { activeCore, _ in
            guard let activeCore, activeCore.isBatteryRAMDirty else { return nil }
            let data = activeCore.exportBatteryRAM()
            activeCore.clearBatteryRAMDirty()
            return data
        }

        if let data = dirtyData, !data.isEmpty {
            try? await saveManager.saveBatterySave(data, for: game)
        }
    }

    public func captureScreenshotPNG() -> Data? {
        frameExchange.captureSnapshot()?.encodePNG()
    }

    public func handleAppBackgrounded() async {
        guard state.isActive else { return }
        pause()
        await persistBatteryRAMIfDirty()
        if settings.autoSaveOnExit {
            _ = try? await saveState(slot: SaveStateRecord.autoSaveSlot, label: "Auto Save")
        }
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

        let thread = Thread { [weak self] in
            let targetFPS: Double = coreBox.withCore { c, _ in c?.targetFPS ?? 60.0 }
            let baseFrameDuration = 1.0 / max(targetFPS, 30.0)
            RealTimeClock.promoteCurrentThread(periodSeconds: baseFrameDuration)

            var nextFrameTime = RealTimeClock.nowSeconds
            var framesSinceTelemetry = 0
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
                    totalWorkSeconds = 0
                    continue
                }

                let workStart = RealTimeClock.nowSeconds
                let (p0, p1) = runtime.readInputs()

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
                        activeCore.setInput(ControllerState(rawValue: p0), player: 0)
                        activeCore.setInput(ControllerState(rawValue: p1), player: 1)

                        let steps = lc.ff
                        for stepIdx in 0..<steps {
                            let passRing = (steps == 1 || stepIdx == steps - 1) ? ringPtr : nil
                            activeCore.stepFrame(audioRing: passRing)
                        }

                        activeCore.withFramebuffer { ptr, w, h in
                            frameExchange.publish(source: ptr, width: w, height: h, aspectRatio: activeCore.aspectRatio)
                        }

                        if frameCounter % 12 == 0, let st = try? activeCore.saveState() {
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
                        return min(100, (avail * 100) / 8192)
                    }()
                    let rewindSecs = Double(rewindCount) * (12.0 / targetFPS)

                    var snapshot = PerformanceTelemetry()
                    snapshot.fps = fps
                    snapshot.frameTimeMs = avgMs
                    snapshot.audioBufferPercent = audioPct
                    snapshot.rewindSecondsAvailable = rewindSecs

                    Task { @MainActor [weak self] in
                        self?.telemetry = snapshot
                    }
                    telemetryStart = workEnd
                    framesSinceTelemetry = 0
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
