import Foundation

public struct AtlasSkin: Decodable, Sendable {
    public let name: String
    public let deck: String
    public let light: String
    public let key: String

    public static let collection: [String: AtlasSkin] = {
        guard let url = CollectionResources.directory?.appendingPathComponent("Skins/atlas.json"),
              let data = try? Data(contentsOf: url),
              let skins = try? JSONDecoder().decode([String: AtlasSkin].self, from: data) else { return [:] }
        return skins
    }()

    public static func imageURL(for system: ConsoleSystem) -> URL? {
        CollectionResources.directory?.appendingPathComponent("Skins/\(system.rawValue).png")
    }
}

public extension ConsoleSystem {
    var atlasSkin: AtlasSkin? { AtlasSkin.collection[rawValue] }
}
