import Foundation
import PixoraCore

/// Discovers and instantiates bundled zero-config production cores and built-in C11 fallback cores.
public struct CoreRegistry: Sendable {
    private let paths: PixoraPaths

    public init(paths: PixoraPaths) {
        self.paths = paths
    }

    public static let builtInDescriptors: [CoreDescriptor] = [
        CoreDescriptor(
            id: NESCore.identifier,
            displayName: "Pixora NES (Fallback C11)",
            version: "0.2.0",
            supportedSystems: [.nes],
            isBuiltIn: true
        ),
        CoreDescriptor(
            id: GameBoyCore.identifier,
            displayName: "Pixora Game Boy / GBC (Fallback C11)",
            version: "0.2.0",
            supportedSystems: [.gb, .gbc],
            isBuiltIn: true
        ),
        CoreDescriptor(
            id: Chip8Core.identifier,
            displayName: "Pixora CHIP-8 (Built-in)",
            version: "0.2.0",
            supportedSystems: [.chip8],
            isBuiltIn: true
        )
    ]

    /// Lists all bundled production cores (highest priority), user-installed cores, and built-in fallback cores.
    public func allAvailableCores() -> [CoreDescriptor] {
        var result = discoverDynamicCores()
        result.append(contentsOf: Self.builtInDescriptors)
        return result
    }

    /// Lists all installed cores supporting a given console system (production cores first).
    public func cores(for system: ConsoleSystem) -> [CoreDescriptor] {
        allAvailableCores().filter { $0.supportedSystems.contains(system) }
    }

    public func hasAvailableCore(for system: ConsoleSystem) -> Bool {
        !cores(for: system).isEmpty
    }

    /// Resolves and instantiates the preferred or highest-accuracy bundled core for a game.
    public func makeCore(for game: GameEntry, restoring requiredCoreID: String? = nil) throws -> any EmulatorCore {
        let candidates = cores(for: game.system)
        let selected: CoreDescriptor?
        if let requiredCoreID {
            guard let match = candidates.first(where: { $0.id == requiredCoreID }) else {
                throw EmulationError.coreLoadFailed("This save needs the core '\(requiredCoreID)'. Your save has been kept.")
            }
            selected = match
        } else if let preferredID = game.preferredCoreID,
           let matched = candidates.first(where: { $0.id == preferredID }) {
            selected = matched
        } else {
            // Prioritize bundled production cores (FCEUmm, Gambatte, VBA-Next, Snes9x, Genesis Plus GX, Beetle PCE)
            // and fall back automatically to built-in C11 cores if running an unbundled dev build.
            selected = candidates.first
        }

        guard let descriptor = selected else {
            throw EmulationError.noCoreAvailable(game.system)
        }
        return try instantiate(descriptor: descriptor, system: game.system)
    }

    public func instantiate(descriptor: CoreDescriptor, system: ConsoleSystem) throws -> any EmulatorCore {
        if descriptor.isBuiltIn {
            switch descriptor.id {
            case NESCore.identifier:     return NESCore()
            case GameBoyCore.identifier: return GameBoyCore(system: system)
            case Chip8Core.identifier:   return Chip8Core()
            default:
                throw EmulationError.coreLoadFailed("Unknown built-in core ID: \(descriptor.id)")
            }
        }
        return try LibretroCore(descriptor: descriptor, system: system, paths: paths)
    }

    /// Imports an optional additional `.dylib` dynamic core into Pixora's managed `Cores/` directory.
    @discardableResult
    public func installExternalCore(from sourceURL: URL) throws -> URL {
        let scoped = sourceURL.startAccessingSecurityScopedResource()
        defer { if scoped { sourceURL.stopAccessingSecurityScopedResource() } }

        try paths.ensureDirectoriesExist()
        let dest = paths.coresDirectory.appendingPathComponent(sourceURL.lastPathComponent)
        let fm = FileManager.default
        if fm.fileExists(atPath: dest.path) {
            try fm.removeItem(at: dest)
        }
        try fm.copyItem(at: sourceURL, to: dest)
        return dest
    }

    private func discoverDynamicCores() -> [CoreDescriptor] {
        var searchDirs: [(url: URL, bundled: Bool)] = []
        if let frameworks = Bundle.main.privateFrameworksURL {
            searchDirs.append((frameworks, true))
        }
        // Also check executable-adjacent Frameworks & local dev build/cores/macos on macOS
        #if os(macOS)
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            searchDirs.append((execDir.appendingPathComponent("../Frameworks", isDirectory: true).standardizedFileURL, true))
        }
        #if DEBUG
        let devCores = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("build/cores/macos", isDirectory: true)
        searchDirs.append((devCores, true))
        #endif
        searchDirs.append((paths.coresDirectory, false))
        #endif

        var found: [CoreDescriptor] = []
        var seenIDs = Set<String>()
        let fm = FileManager.default

        for entry in searchDirs {
            guard let items = try? fm.contentsOfDirectory(at: entry.url, includingPropertiesForKeys: nil) else {
                continue
            }
            for item in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                let ext = item.pathExtension.lowercased()
                let binaryURL: URL
                let stem: String

                if ext == "dylib" {
                    binaryURL = item
                    stem = item.deletingPathExtension().lastPathComponent
                } else if ext == "framework" {
                    stem = item.deletingPathExtension().lastPathComponent
                    let candidate = item.appendingPathComponent(stem)
                    guard fm.fileExists(atPath: candidate.path) else { continue }
                    binaryURL = candidate
                } else {
                    continue
                }

                let systems = inferSystems(forCoreName: stem)
                guard !systems.isEmpty else { continue }

                let coreID = "pixora.core.\(stem.lowercased())"
                guard !seenIDs.contains(coreID) else { continue }
                seenIDs.insert(coreID)

                found.append(CoreDescriptor(
                    id: coreID,
                    displayName: friendlyCoreName(for: stem, bundled: entry.bundled),
                    version: entry.bundled ? "Bundled" : "User",
                    supportedSystems: systems,
                    isBuiltIn: false,
                    binaryURL: binaryURL
                ))
            }
        }
        return found
    }

    private func inferSystems(forCoreName name: String) -> [ConsoleSystem] {
        let lower = name.lowercased()
        var matched: [ConsoleSystem] = []
        for sys in ConsoleSystem.allCases {
            if sys.externalCoreCandidates.contains(where: {
                let key = $0.replacingOccurrences(of: "_libretro", with: "")
                return lower.contains(key)
            }) {
                matched.append(sys)
            }
        }
        return matched
    }

    private func friendlyCoreName(for stem: String, bundled: Bool) -> String {
        let lower = stem.lowercased()
        let base: String
        if lower.contains("fceumm")               { base = "FCEUmm" }
        else if lower.contains("gambatte")        { base = "Gambatte" }
        else if lower.contains("vba_next")        { base = "VBA-Next (HLE BIOS)" }
        else if lower.contains("mgba")            { base = "mGBA" }
        else if lower.contains("snes9x")          { base = "Snes9x" }
        else if lower.contains("melonds")         { base = "melonDS (FreeBIOS)" }
        else if lower.contains("desmume")         { base = "DeSmuME" }
        else if lower.contains("parallel_n64")    { base = "ParaLLEl N64" }
        else if lower.contains("mupen64plus")     { base = "Mupen64Plus-Next" }
        else if lower.contains("genesis_plus_gx") { base = "Genesis Plus GX" }
        else if lower.contains("pcsx_rearmed")    { base = "PCSX-ReARMed (HLE BIOS)" }
        else if lower.contains("pce_fast")        { base = "Beetle PCE Fast" }
        else                                      { base = stem }
        return bundled ? "\(base) (Bundled)" : "\(base) (Custom)"
    }
}
