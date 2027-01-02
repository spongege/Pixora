import Foundation

public enum DSScreenSlice: Sendable {
    case full, top, bottom

    /// The software core publishes top/bottom in one surface, with an optional gap.
    public func rows(width: Int, height: Int) -> Range<Int>? {
        guard width > 0, height > 0 else { return nil }
        if self == .full { return 0..<height }
        let panel = width * 3 / 4
        guard panel > 0, height >= 2 * panel else { return nil }
        return self == .top ? 0..<panel : (height - panel)..<height
    }

    public func pointerY(unit: Double, rows: Range<Int>, height: Int) -> Int16 {
        let row = rows.lowerBound + min(rows.count - 1, Int(min(1, max(0, unit)) * Double(rows.count)))
        return Int16(clamping: Int((Double(row) + 0.5) * 65536 / Double(height)) - 32768)
    }
}
