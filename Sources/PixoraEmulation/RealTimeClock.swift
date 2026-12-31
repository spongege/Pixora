import Foundation
import Darwin.Mach

/// High-precision Mach real-time clock and scheduling helpers for jitter-free 60fps emulation.
enum RealTimeClock {
    private static let ticksToSeconds: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return 1e-9 * Double(info.numer) / Double(info.denom)
    }()

    static var nowSeconds: Double {
        Double(mach_absolute_time()) * ticksToSeconds
    }

    static func waitUntil(_ targetSeconds: Double) {
        guard targetSeconds > nowSeconds else { return }
        let targetTicks = UInt64(targetSeconds / ticksToSeconds)
        mach_wait_until(targetTicks)
    }

    /// Requests real-time Mach time-constraint scheduling on the current emulation thread.
    @discardableResult
    static func promoteCurrentThread(periodSeconds: Double) -> Bool {
        var policy = thread_time_constraint_policy_data_t()
        policy.period = UInt32(max(1.0, periodSeconds / ticksToSeconds))
        policy.computation = UInt32(max(1.0, min(periodSeconds * 0.45, 0.007) / ticksToSeconds))
        policy.constraint = UInt32(max(1.0, min(periodSeconds * 0.90, 0.016) / ticksToSeconds))
        policy.preemptible = 1

        let threadPort = pthread_mach_thread_np(pthread_self())
        let count = mach_msg_type_number_t(
            MemoryLayout<thread_time_constraint_policy_data_t>.size / MemoryLayout<integer_t>.size
        )

        let kr = withUnsafeMutablePointer(to: &policy) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                thread_policy_set(threadPort, thread_policy_flavor_t(THREAD_TIME_CONSTRAINT_POLICY), intPtr, count)
            }
        }
        return kr == KERN_SUCCESS
    }
}
