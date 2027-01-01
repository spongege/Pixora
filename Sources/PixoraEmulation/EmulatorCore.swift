import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import PixoraCore

public enum EmulationError: Error, LocalizedError, Sendable {
    case romFileMissing(String)
    case noCoreAvailable(ConsoleSystem)
    case coreLoadFailed(String)
    case romLoadFailed(String)
    case stateSaveFailed
    case stateLoadFailed(String)
    case sessionNotActive

    public var errorDescription: String? {
        switch self {
        case .romFileMissing(let path):
            return "ROM file not found at \(path)."
        case .noCoreAvailable(let system):
            return "No emulation core is installed for \(system.displayName). Place a compatible core in Pixora's Cores folder."
        case .coreLoadFailed(let reason):
            return "Failed to load emulation core: \(reason)"
        case .romLoadFailed(let reason):
            return "Failed to load ROM into emulation core: \(reason)"
        case .stateSaveFailed:
            return "Emulation core could not serialize save state."
        case .stateLoadFailed(let reason):
            return "Failed to restore save state: \(reason)"
        case .sessionNotActive:
            return "No game session is currently active."
        }
    }
}

/// Metadata describing an installed built-in or external dynamic emulation core.
public struct CoreDescriptor: Identifiable, Sendable, Hashable {
    public let id: String
    public let displayName: String
    public let version: String
    public let supportedSystems: [ConsoleSystem]
    public let isBuiltIn: Bool
    public let binaryURL: URL?

    public init(
        id: String,
        displayName: String,
        version: String,
        supportedSystems: [ConsoleSystem],
        isBuiltIn: Bool,
        binaryURL: URL? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.version = version
        self.supportedSystems = supportedSystems
        self.isBuiltIn = isBuiltIn
        self.binaryURL = binaryURL
    }
}

/// Captured immutable BGRA8888 framebuffer snapshot for thumbnails and screenshots.
public struct FramebufferSnapshot: Sendable {
    public let width: Int
    public let height: Int
    public let bgraPixels: Data

    public init(width: Int, height: Int, bgraPixels: Data) {
        self.width = width
        self.height = height
        self.bgraPixels = bgraPixels
    }

    /// Encodes the BGRA8888 framebuffer into a lossless PNG image (works on both macOS and iOS).
    public func encodePNG() -> Data? {
        guard width > 0, height > 0, bgraPixels.count >= width * height * 4 else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)

        guard let provider = CGDataProvider(data: bgraPixels as CFData),
              let cgImage = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo,
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            return nil
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
    }
}

/// Unified interface implemented by all built-in C11 cores and dynamically loaded external cores.
public protocol EmulatorCore: AnyObject {
    var coreID: String { get }
    var displayName: String { get }
    var system: ConsoleSystem { get }
    var videoWidth: Int { get }
    var videoHeight: Int { get }
    var aspectRatio: Double { get }
    var targetFPS: Double { get }
    var sampleRate: Double { get }

    func loadROM(url: URL, data: Data) throws
    func reset()
    func setInput(_ state: ControllerState, player: Int)
    func setAnalog(_ state: AnalogStickState, player: Int)
    func setPointer(_ state: TouchPointerState)
    var discs: (count: Int, index: Int) { get }
    func selectDisc(_ index: Int) -> Bool
    func stepFrame(audioRing: OpaquePointer?)
    func stepFrames(_ count: Int, audioRing: OpaquePointer?)

    /// Zero-copy read access to the core's latest BGRA8888 framebuffer.
    func withFramebuffer(_ body: (UnsafePointer<UInt32>, Int, Int) -> Void)

    func saveState() throws -> Data
    func loadState(_ data: Data) throws

    func exportBatteryRAM() -> Data?
    func importBatteryRAM(_ data: Data)
    var isBatteryRAMDirty: Bool { get }
    func clearBatteryRAMDirty()

    func applyCheats(_ cheats: [CheatCode])
    func setOption(key: String, value: String)
    func setFastForwardHint(_ enabled: Bool)

    func shutdown()
}

public extension EmulatorCore {
    func stepFrames(_ count: Int, audioRing: OpaquePointer?) {
        guard count > 0 else { return }
        for i in 0..<count {
            stepFrame(audioRing: i == count - 1 ? audioRing : nil)
        }
    }

    func setAnalog(_ state: AnalogStickState, player: Int) {}
    func setPointer(_ state: TouchPointerState) {}
    var discs: (count: Int, index: Int) { (0, 0) }
    func selectDisc(_ index: Int) -> Bool { false }
    func applyCheats(_ cheats: [CheatCode]) {}
    func setOption(key: String, value: String) {}
    func setFastForwardHint(_ enabled: Bool) {}

    func captureSnapshot() -> FramebufferSnapshot? {
        var result: FramebufferSnapshot?
        withFramebuffer { ptr, w, h in
            guard w > 0, h > 0 else { return }
            let data = Data(bytes: ptr, count: w * h * MemoryLayout<UInt32>.size)
            result = FramebufferSnapshot(width: w, height: h, bgraPixels: data)
        }
        return result
    }
}
