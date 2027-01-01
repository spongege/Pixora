import Foundation

public struct AtlasSkin: Decodable, Sendable {
    public let name: String
    public let deck: String
    public let light: String
    public let key: String

    public static let collection = load("Skins")
    private static let relayCollection = load("Skins/Relay")

    private static func load(_ directory: String) -> [String: AtlasSkin] {
        guard let url = CollectionResources.directory?.appendingPathComponent(directory).appendingPathComponent("atlas.json"),
              let data = try? Data(contentsOf: url),
              let skins = try? JSONDecoder().decode([String: AtlasSkin].self, from: data) else { return [:] }
        return skins
    }

    public static func style(for system: ConsoleSystem, theme: ControllerSkinTheme) -> AtlasSkin? {
        switch theme {
        case .relayWorks: return relayCollection[system.rawValue]
        case .nightAtlas: return collection[system.rawValue]
        default: return nil
        }
    }

    public static func imageURL(for system: ConsoleSystem, theme: ControllerSkinTheme = .nightAtlas) -> URL? {
        guard style(for: system, theme: theme) != nil else { return nil }
        let folder = theme == .relayWorks ? "Skins/Relay" : "Skins"
        return CollectionResources.directory?.appendingPathComponent(folder).appendingPathComponent("\(system.rawValue).png")
    }
}

public extension ConsoleSystem {
    var atlasSkin: AtlasSkin? { AtlasSkin.collection[rawValue] }
}
