import Foundation
import os

/// Thread-safe double-buffered BGRA8888 framebuffer bridge between the emulation loop and Metal renderer.
public final class FrameExchange: @unchecked Sendable {
    private var lock = os_unfair_lock()
    private var pixels: [UInt32] = []
    private var width: Int = 0
    private var height: Int = 0
    private var aspectRatio: Double = 4.0 / 3.0
    private var sequence: UInt64 = 0

    public init() {}

    /// Publishes a newly rendered frame from the emulation thread.
    public func publish(
        source: UnsafePointer<UInt32>,
        width: Int,
        height: Int,
        aspectRatio: Double
    ) {
        guard width > 0, height > 0 else { return }
        let count = width * height
        os_unfair_lock_lock(&lock)
        if pixels.count != count {
            pixels = [UInt32](repeating: 0xFF000000, count: count)
        }
        pixels.withUnsafeMutableBufferPointer { dst in
            dst.baseAddress?.update(from: source, count: count)
        }
        self.width = width
        self.height = height
        self.aspectRatio = aspectRatio
        self.sequence &+= 1
        os_unfair_lock_unlock(&lock)
    }

    /// Reads the latest frame if `sequence != lastSequence`. Returns the new sequence number, or `lastSequence` if unchanged.
    @discardableResult
    public func consumeIfUpdated(
        lastSequence: UInt64,
        _ reader: (_ pixels: UnsafePointer<UInt32>, _ width: Int, _ height: Int, _ aspectRatio: Double) -> Void
    ) -> UInt64 {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        guard sequence != lastSequence, width > 0, height > 0, !pixels.isEmpty else {
            return lastSequence
        }
        let w = width
        let h = height
        let ar = aspectRatio
        let seq = sequence
        pixels.withUnsafeBufferPointer { buf in
            if let base = buf.baseAddress {
                reader(base, w, h, ar)
            }
        }
        return seq
    }

    /// Captures an immutable snapshot for thumbnails or screenshots.
    public func captureSnapshot() -> FramebufferSnapshot? {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        guard width > 0, height > 0, !pixels.isEmpty else { return nil }
        let data = pixels.withUnsafeBytes { Data($0) }
        return FramebufferSnapshot(width: width, height: height, bgraPixels: data)
    }

    public func clear() {
        os_unfair_lock_lock(&lock)
        pixels.removeAll(keepingCapacity: true)
        width = 0
        height = 0
        sequence &+= 1
        os_unfair_lock_unlock(&lock)
    }
}
