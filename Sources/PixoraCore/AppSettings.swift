import Foundation
import Combine

public enum SkinDisplay: String, Sendable {
    case portrait, landscape, desktop
}

public enum SkinChoice: Hashable, Codable, Sendable {
    case builtIn(ControllerSkinTheme)
    case custom(String)
}

/// Persistent user preferences shared across macOS and iPhone.
@MainActor
public final class AppSettings: ObservableObject {
    private enum Keys {
        static let videoFilter = "pixora.videoFilter"
        static let aspectMode = "pixora.aspectMode"
        static let dmgPalette = "pixora.dmgPalette"
        static let dsScreenLayout = "pixora.dsScreenLayout"
        static let audioVolume = "pixora.audioVolume"
        static let isMuted = "pixora.isMuted"
        static let respectSilentSwitch = "pixora.respectSilentSwitch"
        static let mixWithBackgroundAudio = "pixora.mixWithBackgroundAudio"
        static let fastForwardMultiplier = "pixora.fastForwardMultiplier"
        static let rewindEnabled = "pixora.rewindEnabled"
        static let autoSaveOnExit = "pixora.autoSaveOnExit"
        static let autoLoadOnLaunch = "pixora.autoLoadOnLaunch"
        static let autoFetchArtwork = "pixora.autoFetchArtwork"
        static let showPerformanceHUD = "pixora.showPerformanceHUD"
        static let hapticsEnabled = "pixora.hapticsEnabled"
        static let virtualPadOpacity = "pixora.virtualPadOpacity"
        static let virtualPadScale = "pixora.virtualPadScale"
        static let controllerSkinTheme = "pixora.controllerSkinTheme"
        static let skinOverrides = "pixora.skinOverrides"
        static let activeCustomSkinID = "pixora.activeCustomSkinID"
        static let syncFolderBookmark = "pixora.syncFolderBookmark"
        static let syncFolderDisplayName = "pixora.syncFolderDisplayName"
        static let autoSyncOnLaunch = "pixora.autoSyncOnLaunch"
        static let syncIncludeROMs = "pixora.syncIncludeROMs"
        static let librarySortOrder = "pixora.librarySortOrder"
    }

    private let defaults: UserDefaults

    @Published public var videoFilter: VideoFilter {
        didSet { defaults.set(videoFilter.rawValue, forKey: Keys.videoFilter) }
    }

    @Published public var aspectMode: AspectMode {
        didSet { defaults.set(aspectMode.rawValue, forKey: Keys.aspectMode) }
    }

    @Published public var dmgPalette: DMGPalette {
        didSet { defaults.set(dmgPalette.rawValue, forKey: Keys.dmgPalette) }
    }

    @Published public var dsScreenLayout: DSScreenLayout {
        didSet { defaults.set(dsScreenLayout.rawValue, forKey: Keys.dsScreenLayout) }
    }

    @Published public var audioVolume: Float {
        didSet { defaults.set(audioVolume, forKey: Keys.audioVolume) }
    }

    @Published public var isMuted: Bool {
        didSet { defaults.set(isMuted, forKey: Keys.isMuted) }
    }

    @Published public var respectSilentSwitch: Bool {
        didSet { defaults.set(respectSilentSwitch, forKey: Keys.respectSilentSwitch) }
    }

    @Published public var mixWithBackgroundAudio: Bool {
        didSet { defaults.set(mixWithBackgroundAudio, forKey: Keys.mixWithBackgroundAudio) }
    }

    @Published public var fastForwardMultiplier: Int {
        didSet { defaults.set(fastForwardMultiplier, forKey: Keys.fastForwardMultiplier) }
    }

    @Published public var rewindEnabled: Bool {
        didSet { defaults.set(rewindEnabled, forKey: Keys.rewindEnabled) }
    }

    @Published public var autoSaveOnExit: Bool {
        didSet { defaults.set(autoSaveOnExit, forKey: Keys.autoSaveOnExit) }
    }

    @Published public var autoLoadOnLaunch: Bool {
        didSet { defaults.set(autoLoadOnLaunch, forKey: Keys.autoLoadOnLaunch) }
    }

    @Published public var autoFetchArtwork: Bool {
        didSet { defaults.set(autoFetchArtwork, forKey: Keys.autoFetchArtwork) }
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

    @Published public var virtualPadScale: Double {
        didSet { defaults.set(virtualPadScale, forKey: Keys.virtualPadScale) }
    }

    @Published public var controllerSkinTheme: ControllerSkinTheme {
        didSet { defaults.set(controllerSkinTheme.rawValue, forKey: Keys.controllerSkinTheme) }
    }

    @Published public var activeCustomSkinID: String? {
        didSet { defaults.set(activeCustomSkinID, forKey: Keys.activeCustomSkinID) }
    }

    @Published public var touchLayouts: TouchLayouts {
        didSet { defaults.set(try? JSONEncoder().encode(touchLayouts), forKey: "pixora.touchLayouts.v1") }
    }

    @Published private var skinOverrides: [String: SkinChoice] {
        didSet { defaults.set(try? JSONEncoder().encode(skinOverrides), forKey: Keys.skinOverrides) }
    }

    public func skinChoice(for system: ConsoleSystem, display: SkinDisplay) -> SkinChoice? {
        skinOverrides["\(system.rawValue).\(display.rawValue)"]
    }

    public func setSkinChoice(_ choice: SkinChoice?, for system: ConsoleSystem, display: SkinDisplay) {
        skinOverrides["\(system.rawValue).\(display.rawValue)"] = choice
    }

    public func resolvedSkin(for system: ConsoleSystem, display: SkinDisplay, installed: [CustomSkinDescriptor])
        -> (theme: ControllerSkinTheme, custom: CustomSkinDescriptor?) {
        func installedSkin(_ id: String?) -> CustomSkinDescriptor? {
            installed.first { $0.id == id && ($0.systemRawValue == nil || $0.systemRawValue == system.rawValue) }
        }
        switch skinChoice(for: system, display: display) {
        case .builtIn(let theme):
            return (theme, nil)
        case .custom(let id):
            if let skin = installedSkin(id) { return (controllerSkinTheme, skin) }
        case nil:
            break
        }
        return (controllerSkinTheme, installedSkin(activeCustomSkinID))
    }

    @Published public var syncFolderBookmark: Data? {
        didSet { defaults.set(syncFolderBookmark, forKey: Keys.syncFolderBookmark) }
    }

    @Published public var syncFolderDisplayName: String? {
        didSet { defaults.set(syncFolderDisplayName, forKey: Keys.syncFolderDisplayName) }
    }

    @Published public var autoSyncOnLaunch: Bool {
        didSet { defaults.set(autoSyncOnLaunch, forKey: Keys.autoSyncOnLaunch) }
    }

    @Published public var syncIncludeROMs: Bool {
        didSet { defaults.set(syncIncludeROMs, forKey: Keys.syncIncludeROMs) }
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

        let paletteRaw = defaults.string(forKey: Keys.dmgPalette) ?? DMGPalette.classicDMG.rawValue
        self.dmgPalette = DMGPalette(rawValue: paletteRaw) ?? .classicDMG

        let dsRaw = defaults.string(forKey: Keys.dsScreenLayout) ?? DSScreenLayout.topBottom.rawValue
        self.dsScreenLayout = DSScreenLayout(rawValue: dsRaw) ?? .topBottom

        self.audioVolume = defaults.object(forKey: Keys.audioVolume) != nil ? defaults.float(forKey: Keys.audioVolume) : 0.85
        self.isMuted = defaults.bool(forKey: Keys.isMuted)
        self.respectSilentSwitch = defaults.object(forKey: Keys.respectSilentSwitch) != nil ? defaults.bool(forKey: Keys.respectSilentSwitch) : true
        self.mixWithBackgroundAudio = defaults.object(forKey: Keys.mixWithBackgroundAudio) != nil ? defaults.bool(forKey: Keys.mixWithBackgroundAudio) : true

        let ff = defaults.integer(forKey: Keys.fastForwardMultiplier)
        self.fastForwardMultiplier = [2, 3, 4, 8].contains(ff) ? ff : 2

        self.rewindEnabled = defaults.object(forKey: Keys.rewindEnabled) != nil ? defaults.bool(forKey: Keys.rewindEnabled) : true
        self.autoSaveOnExit = defaults.object(forKey: Keys.autoSaveOnExit) != nil ? defaults.bool(forKey: Keys.autoSaveOnExit) : true
        self.autoLoadOnLaunch = defaults.object(forKey: Keys.autoLoadOnLaunch) != nil ? defaults.bool(forKey: Keys.autoLoadOnLaunch) : false
        self.autoFetchArtwork = defaults.object(forKey: Keys.autoFetchArtwork) != nil ? defaults.bool(forKey: Keys.autoFetchArtwork) : true
        self.showPerformanceHUD = defaults.bool(forKey: Keys.showPerformanceHUD)
        self.hapticsEnabled = defaults.object(forKey: Keys.hapticsEnabled) != nil ? defaults.bool(forKey: Keys.hapticsEnabled) : true

        let opacity = defaults.object(forKey: Keys.virtualPadOpacity) != nil ? defaults.double(forKey: Keys.virtualPadOpacity) : 0.86
        self.virtualPadOpacity = min(max(opacity, 0.35), 1.0)

        let padScale = defaults.object(forKey: Keys.virtualPadScale) != nil ? defaults.double(forKey: Keys.virtualPadScale) : 1.0
        self.virtualPadScale = min(max(padScale, 0.8), 1.25)

        let skinRaw = defaults.string(forKey: Keys.controllerSkinTheme) ?? ControllerSkinTheme.nightAtlas.rawValue
        self.controllerSkinTheme = ControllerSkinTheme(rawValue: skinRaw) ?? .nightAtlas
        self.activeCustomSkinID = defaults.string(forKey: Keys.activeCustomSkinID)
        self.touchLayouts = defaults.data(forKey: "pixora.touchLayouts.v1").flatMap {
            try? JSONDecoder().decode(TouchLayouts.self, from: $0)
        } ?? TouchLayouts()
        self.skinOverrides = defaults.data(forKey: Keys.skinOverrides).flatMap {
            try? JSONDecoder().decode([String: SkinChoice].self, from: $0)
        } ?? [:]
        self.syncFolderBookmark = defaults.data(forKey: Keys.syncFolderBookmark)
        self.syncFolderDisplayName = defaults.string(forKey: Keys.syncFolderDisplayName)
        self.autoSyncOnLaunch = defaults.object(forKey: Keys.autoSyncOnLaunch) != nil ? defaults.bool(forKey: Keys.autoSyncOnLaunch) : false
        self.syncIncludeROMs = defaults.bool(forKey: Keys.syncIncludeROMs)

        let sortRaw = defaults.string(forKey: Keys.librarySortOrder) ?? LibrarySortOrder.recentlyPlayed.rawValue
        self.librarySortOrder = LibrarySortOrder(rawValue: sortRaw) ?? .recentlyPlayed
    }
}
