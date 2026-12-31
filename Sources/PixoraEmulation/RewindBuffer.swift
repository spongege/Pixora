import Foundation

/// Bounded-memory ring buffer storing periodic save states for instant gameplay rewind.
public final class RewindBuffer {
    private var states: [Data] = []
    private var totalBytes: Int = 0
    private let maxBytes: Int
    private let maxSnapshots: Int

    public init(maxBytes: Int = 24 * 1024 * 1024, maxSnapshots: Int = 180) {
        self.maxBytes = maxBytes
        self.maxSnapshots = maxSnapshots
    }

    public var count: Int { states.count }
    public var isEmpty: Bool { states.isEmpty }

    public func push(_ state: Data) {
        guard !state.isEmpty, state.count <= maxBytes else { return }
        states.append(state)
        totalBytes += state.count
        while (totalBytes > maxBytes || states.count > maxSnapshots), !states.isEmpty {
            let removed = states.removeFirst()
            totalBytes -= removed.count
        }
    }

    public func popLatest() -> Data? {
        guard let last = states.popLast() else { return nil }
        totalBytes -= last.count
        return last
    }

    public func clear() {
        states.removeAll(keepingCapacity: false)
        totalBytes = 0
    }
}
