import Foundation
import Combine

/// Persistent user preferences shared across macOS and iPhone.
@MainActor
public final class AppSettings: ObservableObject {
    private enum Keys {
        static let videoFilter = "pixora.videoFilter"
        static let aspectMode = "pixora.aspectMode"
        static let audioVolume = "pixora.audioVolume"
        static let isMuted = "pixora.isMuted"
        static let fastForwardMultiplier = "pixora.fastForwardMultiplier"
        static let autoSaveOnExit = "pixora.autoSaveOnExit"
        static let autoLoadOnLaunch = "pixora.autoLoadOnLaunch"
        static let showPerformanceHUD = "pixora.showPerformanceHUD"
        static let hapticsEnabled = "pixora.hapticsEnabled"
        static let virtualPadOpacity = "pixora.virtualPadOpacity"
        static let librarySortOrder = "pixora.librarySortOrder"
    }

    private let defaults: UserDefaults

    @Published public var videoFilter: VideoFilter {
        didSet { defaults.set(videoFilter.rawValue, forKey: Keys.videoFilter) }
    }

    @Published public var aspectMode: AspectMode {
        didSet { defaults.set(aspectMode.rawValue, forKey: Keys.aspectMode) }
    }

    @Published public var audioVolume: Float {
        didSet { defaults.set(audioVolume, forKey: Keys.audioVolume) }
    }

    @Published public var isMuted: Bool {
        didSet { defaults.set(isMuted, forKey: Keys.isMuted) }
    }

    @Published public var fastForwardMultiplier: Int {
        didSet { defaults.set(fastForwardMultiplier, forKey: Keys.fastForwardMultiplier) }
    }

    @Published public var autoSaveOnExit: Bool {
        didSet { defaults.set(autoSaveOnExit, forKey: Keys.autoSaveOnExit) }
    }

    @Published public var autoLoadOnLaunch: Bool {
        didSet { defaults.set(autoLoadOnLaunch, forKey: Keys.autoLoadOnLaunch) }
    }

    @Published public var showPerformanceHUD: Bool {
        didSet { defaults.set(showPerformanceHUD, forKey: Keys.showPerformanceHUD) }
    }

    @Published public var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Keys.hapticsEnabled) }
    }

    @Published public var virtualPadOpacity: Double {
        didSet { defaults.set(virtualPadOpacity, forKey: Keys.virtualPadOpacity) }
    }

    @Published public var librarySortOrder: LibrarySortOrder {
        didSet { defaults.set(librarySortOrder.rawValue, forKey: Keys.librarySortOrder) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let filterRaw = defaults.string(forKey: Keys.videoFilter) ?? VideoFilter.sharpPixel.rawValue
        self.videoFilter = VideoFilter(rawValue: filterRaw) ?? .sharpPixel

        let aspectRaw = defaults.string(forKey: Keys.aspectMode) ?? AspectMode.nativeAspect.rawValue
        self.aspectMode = AspectMode(rawValue: aspectRaw) ?? .nativeAspect

        self.audioVolume = defaults.object(forKey: Keys.audioVolume) != nil ? defaults.float(forKey: Keys.audioVolume) : 0.85
        self.isMuted = defaults.bool(forKey: Keys.isMuted)

        let ff = defaults.integer(forKey: Keys.fastForwardMultiplier)
        self.fastForwardMultiplier = [2, 3, 4].contains(ff) ? ff : 2

        self.autoSaveOnExit = defaults.object(forKey: Keys.autoSaveOnExit) != nil ? defaults.bool(forKey: Keys.autoSaveOnExit) : true
        self.autoLoadOnLaunch = defaults.object(forKey: Keys.autoLoadOnLaunch) != nil ? defaults.bool(forKey: Keys.autoLoadOnLaunch) : false
        self.showPerformanceHUD = defaults.bool(forKey: Keys.showPerformanceHUD)
        self.hapticsEnabled = defaults.object(forKey: Keys.hapticsEnabled) != nil ? defaults.bool(forKey: Keys.hapticsEnabled) : true

        let opacity = defaults.object(forKey: Keys.virtualPadOpacity) != nil ? defaults.double(forKey: Keys.virtualPadOpacity) : 0.82
        self.virtualPadOpacity = min(max(opacity, 0.35), 1.0)

        let sortRaw = defaults.string(forKey: Keys.librarySortOrder) ?? LibrarySortOrder.recentlyPlayed.rawValue
        self.librarySortOrder = LibrarySortOrder(rawValue: sortRaw) ?? .recentlyPlayed
    }
}
