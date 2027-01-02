import Foundation
import CoreGraphics

/// Centers use fractions of the pad, so the same layout survives a change in viewport size.
public struct TouchPlacement: Codable, Equatable, Sendable {
    public var x: Double?
    public var y: Double?
    public var scale: Double

    public init(x: Double? = nil, y: Double? = nil, scale: Double = 1) {
        self.x = x
        self.y = y
        self.scale = scale
    }

    public func frame(default original: CGRect, in bounds: CGRect) -> CGRect {
        let zoom = min(1.6, max(0.65, scale))
        let w = min(bounds.width, original.width * zoom)
        let h = min(bounds.height, original.height * zoom)
        let centerX = x.map { bounds.minX + bounds.width * $0 } ?? original.midX
        let centerY = y.map { bounds.minY + bounds.height * $0 } ?? original.midY
        return CGRect(x: min(bounds.maxX - w, max(bounds.minX, centerX - w / 2)),
                      y: min(bounds.maxY - h, max(bounds.minY, centerY - h / 2)), width: w, height: h)
    }
}

public struct TouchLayouts: Codable, Sendable {
    private var profiles: [String: [String: TouchPlacement]] = [:]
    public init() {}

    private func key(_ system: ConsoleSystem, _ game: String?, _ landscape: Bool) -> String {
        "\(system.rawValue)/\(landscape ? "landscape" : "portrait")/\(game ?? "console")"
    }

    public func resolved(system: ConsoleSystem, game: String?, landscape: Bool) -> [String: TouchPlacement] {
        let standard = profiles[key(system, nil, landscape)] ?? [:]
        guard let game else { return standard }
        return standard.merging(profiles[key(system, game, landscape)] ?? [:]) { _, override in override }
    }

    public mutating func set(_ value: TouchPlacement, control: String, system: ConsoleSystem, game: String?, landscape: Bool) {
        profiles[key(system, game, landscape), default: [:]][control] = value
    }

    public mutating func reset(system: ConsoleSystem, game: String?, landscape: Bool) {
        profiles.removeValue(forKey: key(system, game, landscape))
    }
}
