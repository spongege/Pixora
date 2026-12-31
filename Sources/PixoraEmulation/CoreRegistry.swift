import Foundation
import PixoraCore

/// Discovers and instantiates built-in C11 cores and optional external dynamic cores.
public struct CoreRegistry: Sendable {
    private let paths: PixoraPaths

    public init(paths: PixoraPaths) {
        self.paths = paths
    }

    public static let builtInDescriptors: [CoreDescriptor] = [
        CoreDescriptor(
            id: NESCore.identifier,
            displayName: "Pixora NES (Built-in)",
            version: "0.1.0",
            supportedSystems: [.nes],
            isBuiltIn: true
        ),
        CoreDescriptor(
            id: GameBoyCore.identifier,
            displayName: "Pixora Game Boy / GBC (Built-in)",
            version: "0.1.0",
            supportedSystems: [.gb, .gbc],
            isBuiltIn: true
        ),
        CoreDescriptor(
            id: Chip8Core.identifier,
            displayName: "Pixora CHIP-8 (Built-in)",
            version: "0.1.0",
            supportedSystems: [.chip8],
            isBuiltIn: true
        )
    ]

    /// Lists all available built-in and dynamically discovered external cores.
    public func allAvailableCores() -> [CoreDescriptor] {
        var result = Self.builtInDescriptors
        result.append(contentsOf: discoverExternalCores())
        return result
    }

    /// Lists all installed cores supporting a given console system.
    public func cores(for system: ConsoleSystem) -> [CoreDescriptor] {
        allAvailableCores().filter { $0.supportedSystems.contains(system) }
    }

    public func hasAvailableCore(for system: ConsoleSystem) -> Bool {
        !cores(for: system).isEmpty
    }

    /// Resolves and instantiates the preferred or default core for a game.
    public func makeCore(for game: GameEntry) throws -> any EmulatorCore {
        let candidates = cores(for: game.system)
        let selected: CoreDescriptor?
        if let preferredID = game.preferredCoreID,
           let matched = candidates.first(where: { $0.id == preferredID }) {
            selected = matched
        } else {
            // Prefer built-in cores for zero-setup reliability; fallback to external dynamic cores
            selected = candidates.first(where: \.isBuiltIn) ?? candidates.first
        }

        guard let descriptor = selected else {
            throw EmulationError.noCoreAvailable(game.system)
        }
        return try instantiate(descriptor: descriptor, system: game.system)
    }

    public func instantiate(descriptor: CoreDescriptor, system: ConsoleSystem) throws -> any EmulatorCore {
        if descriptor.isBuiltIn {
            switch descriptor.id {
            case NESCore.identifier:   return NESCore()
            case GameBoyCore.identifier: return GameBoyCore(system: system)
            case Chip8Core.identifier: return Chip8Core()
            default:
                throw EmulationError.coreLoadFailed("Unknown built-in core ID: \(descriptor.id)")
            }
        }
        return try LibretroCore(descriptor: descriptor, system: system, paths: paths)
    }

    /// Imports a user-supplied `.dylib` dynamic core into Pixora's managed `Cores/` directory.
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

    private func discoverExternalCores() -> [CoreDescriptor] {
        var searchDirs: [URL] = [paths.coresDirectory]
        if let frameworks = Bundle.main.privateFrameworksURL {
            searchDirs.append(frameworks)
        }

        var found: [CoreDescriptor] = []
        var seenIDs = Set<String>()
        let fm = FileManager.default

        for dir in searchDirs {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
                continue
            }
            for item in items {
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

                let coreID = "pixora.external.\(stem.lowercased())"
                guard !seenIDs.contains(coreID) else { continue }
                seenIDs.insert(coreID)

                found.append(CoreDescriptor(
                    id: coreID,
                    displayName: "\(stem) (External)",
                    version: "Dynamic",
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
            if sys.externalCoreCandidates.contains(where: { lower.contains($0.replacingOccurrences(of: "_libretro", with: "")) }) {
                matched.append(sys)
            }
        }
        return matched
    }
}
