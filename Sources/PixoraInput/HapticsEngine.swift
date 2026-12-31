import Foundation

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Tactile feedback helper for handheld virtual buttons and save-state actions.
@MainActor
public final class HapticsEngine {
    public var isEnabled: Bool = true

    #if os(iOS)
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    #endif

    public init(isEnabled: Bool = true) {
        self.isEnabled = isEnabled
        #if os(iOS)
        lightImpact.prepare()
        mediumImpact.prepare()
        #endif
    }

    public func triggerButtonTap() {
        guard isEnabled else { return }
        #if os(iOS)
        lightImpact.impactOccurred()
        #endif
    }

    public func triggerActionConfirm() {
        guard isEnabled else { return }
        #if os(iOS)
        mediumImpact.impactOccurred()
        #elseif os(macOS)
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        #endif
    }
}
