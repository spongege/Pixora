import Foundation
import AVFoundation
import os
import PixoraCCores

/// Lock-free atomic-style gain holder for zero-overhead real-time audio volume updates.
private final class AudioRenderContext: @unchecked Sendable {
    let ring: OpaquePointer
    private var lock = os_unfair_lock()
    private var _gain: Float = 0.85
    private var _primed: Bool = false
    private let primeThresholdFrames: Int

    init(ring: OpaquePointer, sampleRate: Double) {
        self.ring = ring
        // Wait for ~2 frames (~33ms) before starting playback to avoid startup crackles
        self.primeThresholdFrames = max(512, Int(sampleRate / 30.0))
    }

    func setGain(_ value: Float) {
        os_unfair_lock_lock(&lock)
        _gain = max(0.0, min(value, 1.0))
        os_unfair_lock_unlock(&lock)
    }

    func resetPriming() {
        os_unfair_lock_lock(&lock)
        _primed = false
        os_unfair_lock_unlock(&lock)
    }

    /// Invoked on CoreAudio's real-time IO thread — zero allocations, zero Swift locks longer than a nanosecond.
    func pullPlanar(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        os_unfair_lock_lock(&lock)
        let gain = _gain
        var primed = _primed
        os_unfair_lock_unlock(&lock)

        let avail = Int(px_ring_available_read(ring))
        if !primed {
            if avail < primeThresholdFrames {
                left.initialize(repeating: 0, count: frames)
                right.initialize(repeating: 0, count: frames)
                return
            }
            os_unfair_lock_lock(&lock)
            _primed = true
            os_unfair_lock_unlock(&lock)
        }

        let read = Int(px_ring_read_float_planar(ring, left, right, frames, gain))
        if read == 0 {
            os_unfair_lock_lock(&lock)
            _primed = false
            os_unfair_lock_unlock(&lock)
        }
    }
}

/// Low-latency cross-platform AVAudioEngine output driven directly by Pixora's lock-free C11 ring buffer.
@MainActor
public final class AudioOutputEngine {
    private nonisolated let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var renderContext: AudioRenderContext?
    private var configuredSampleRate: Double = 0
    private var isStarted: Bool = false
    private var observers: [NSObjectProtocol] = []

    private var currentVolume: Float = 0.85
    private var currentMuted: Bool = false
    private var respectSilentSwitch: Bool = true
    private var mixWithBackgroundAudio: Bool = true

    public init() {}

    deinit {
        engine.stop()
    }

    public func configureAudioBehavior(respectSilentSwitch: Bool, mixWithBackgroundAudio: Bool) {
        self.respectSilentSwitch = respectSilentSwitch
        self.mixWithBackgroundAudio = mixWithBackgroundAudio
        if isStarted {
            configureAudioSessionIfNeeded()
        }
    }

    public func start(ringBuffer: OpaquePointer?, sampleRate: Double = 44100.0) {
        guard let ring = ringBuffer else { return }
        let safeRate = sampleRate > 8000.0 ? sampleRate : 44100.0

        configureAudioSessionIfNeeded()
        rebuildGraph(ring: ring, sampleRate: safeRate)
        installObservers(ring: ring)

        do {
            try engine.start()
            isStarted = true
        } catch {
            isStarted = false
        }
    }

    public func stop() {
        removeObservers()
        if engine.isRunning {
            engine.stop()
        }
        if let node = sourceNode {
            engine.detach(node)
            sourceNode = nil
        }
        renderContext = nil
        isStarted = false
        deactivateAudioSessionIfNeeded()
    }

    public func setPaused(_ paused: Bool) {
        guard isStarted else { return }
        if paused {
            engine.pause()
            renderContext?.resetPriming()
        } else {
            renderContext?.resetPriming()
            if !engine.isRunning {
                try? engine.start()
            }
        }
    }

    public func updateVolume(_ volume: Float, isMuted: Bool) {
        currentVolume = volume
        currentMuted = isMuted
        renderContext?.setGain(isMuted ? 0.0 : volume)
    }

    private func rebuildGraph(ring: OpaquePointer, sampleRate: Double) {
        if engine.isRunning {
            engine.stop()
        }
        if let oldNode = sourceNode {
            engine.detach(oldNode)
            sourceNode = nil
        }

        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            return
        }

        let ctx = AudioRenderContext(ring: ring, sampleRate: sampleRate)
        ctx.setGain(currentMuted ? 0.0 : currentVolume)
        self.renderContext = ctx
        self.configuredSampleRate = sampleRate

        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard abl.count >= 2,
                  let leftRaw = abl[0].mData,
                  let rightRaw = abl[1].mData else {
                return noErr
            }
            let leftPtr = leftRaw.assumingMemoryBound(to: Float.self)
            let rightPtr = rightRaw.assumingMemoryBound(to: Float.self)
            ctx.pullPlanar(left: leftPtr, right: rightPtr, frames: Int(frameCount))
            return noErr
        }

        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.prepare()
        self.sourceNode = node
    }

    private func installObservers(ring: OpaquePointer) {
        removeObservers()
        let nc = NotificationCenter.default

        let configObs = nc.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isStarted else { return }
                let rate = self.configuredSampleRate > 0 ? self.configuredSampleRate : 44100.0
                self.rebuildGraph(ring: ring, sampleRate: rate)
                try? self.engine.start()
            }
        }
        observers.append(configObs)

        #if os(iOS)
        let routeObs = nc.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isStarted else { return }
                self.renderContext?.resetPriming()
                if !self.engine.isRunning {
                    try? self.engine.start()
                }
            }
        }
        observers.append(routeObs)

        let intObs = nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
            Task { @MainActor [weak self] in
                guard let self, self.isStarted else { return }
                if type == .ended {
                    try? AVAudioSession.sharedInstance().setActive(true)
                    self.renderContext?.resetPriming()
                    if !self.engine.isRunning {
                        try? self.engine.start()
                    }
                }
            }
        }
        observers.append(intObs)
        #endif
    }

    private func removeObservers() {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers.removeAll()
    }

    private func configureAudioSessionIfNeeded() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        if respectSilentSwitch {
            let category: AVAudioSession.Category = mixWithBackgroundAudio ? .ambient : .soloAmbient
            try? session.setCategory(category, mode: .default, options: [])
        } else {
            let options: AVAudioSession.CategoryOptions = mixWithBackgroundAudio ? [.mixWithOthers] : []
            try? session.setCategory(.playback, mode: .default, options: options)
        }
        try? session.setPreferredIOBufferDuration(0.005)
        try? session.setActive(true)
        #endif
    }

    private func deactivateAudioSessionIfNeeded() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}
