import Foundation

/// Manages user-imported custom controller skin packs (`.pxskin` ZIP bundles or `.json` descriptors) under `Skins/`.
public struct SkinManager: Sendable {
    private let paths: PixoraPaths

    public init(paths: PixoraPaths) {
        self.paths = paths
    }

    public func listCustomSkins() -> [CustomSkinDescriptor] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: paths.skinsDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let decoder = JSONDecoder()
        var skins: [CustomSkinDescriptor] = []
        for item in items where item.pathExtension.lowercased() == "json" {
            if let data = try? Data(contentsOf: item),
               let desc = try? decoder.decode(CustomSkinDescriptor.self, from: data) {
                skins.append(desc)
            }
        }
        return skins.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func backgroundImageURL(for skin: CustomSkinDescriptor) -> URL? {
        guard let name = skin.backgroundImageFileName else { return nil }
        return paths.skinsDirectory.appendingPathComponent(name)
    }

    /// Imports either a `.json` skin descriptor or a `.pxskin` / `.zip` bundle containing `skin.json` + optional PNG background.
    @discardableResult
    public func importSkin(from sourceURL: URL) throws -> CustomSkinDescriptor {
        let scoped = sourceURL.startAccessingSecurityScopedResource()
        defer { if scoped { sourceURL.stopAccessingSecurityScopedResource() } }

        try paths.ensureDirectoriesExist()
        let data = try Data(contentsOf: sourceURL)
        let ext = sourceURL.pathExtension.lowercased()

        if ext == "zip" || ext == "pxskin" {
            let entries = try ZipExtractor.extractEntries(from: data)
            guard let jsonEntry = entries.first(where: { $0.fileName.lowercased().hasSuffix(".json") }) else {
                throw ZipExtractorError.invalidArchive
            }
            var desc = try JSONDecoder().decode(CustomSkinDescriptor.self, from: jsonEntry.data)
            if let imgEntry = entries.first(where: {
                let lower = $0.fileName.lowercased()
                return lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg")
            }) {
                let imgName = "\(desc.id)_\(imgEntry.fileName)"
                try imgEntry.data.write(to: paths.skinsDirectory.appendingPathComponent(imgName), options: .atomic)
                desc.backgroundImageFileName = imgName
            }
            try saveDescriptor(desc)
            return desc
        } else {
            let desc = try JSONDecoder().decode(CustomSkinDescriptor.self, from: data)
            try saveDescriptor(desc)
            return desc
        }
    }

    public func saveDescriptor(_ desc: CustomSkinDescriptor) throws {
        try paths.ensureDirectoriesExist()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let out = try encoder.encode(desc)
        let dest = paths.skinsDirectory.appendingPathComponent("\(desc.id).json")
        try out.write(to: dest, options: .atomic)
    }

    public func deleteSkin(_ skin: CustomSkinDescriptor) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: paths.skinsDirectory.appendingPathComponent("\(skin.id).json"))
        if let imgURL = backgroundImageURL(for: skin) {
            try? fm.removeItem(at: imgURL)
        }
    }
}
