import Foundation

/// Thread-safe per-game cheat code store persisted as atomic JSON files under Library/Cheats/.
public actor CheatStore {
    private let paths: PixoraPaths
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(paths: PixoraPaths) {
        self.paths = paths
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    public func cheats(for gameID: UUID) -> [CheatCode] {
        let url = paths.cheatsFileURL(for: gameID)
        guard let data = try? Data(contentsOf: url),
              let list = try? decoder.decode([CheatCode].self, from: data) else {
            return []
        }
        return list.sorted { $0.createdAt < $1.createdAt }
    }

    public func enabledCheats(for gameID: UUID) -> [CheatCode] {
        cheats(for: gameID).filter(\.isEnabled)
    }

    @discardableResult
    public func add(gameID: UUID, name: String, code: String, format: CheatFormat) throws -> CheatCode {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        var list = cheats(for: gameID)
        let entry = CheatCode(
            gameID: gameID,
            name: trimmedName.isEmpty ? "Cheat \(list.count + 1)" : trimmedName,
            code: trimmedCode,
            format: format,
            isEnabled: true
        )
        list.append(entry)
        try persist(list, for: gameID)
        return entry
    }

    @discardableResult
    public func toggle(id: UUID, gameID: UUID) throws -> [CheatCode] {
        var list = cheats(for: gameID)
        if let idx = list.firstIndex(where: { $0.id == id }) {
            list[idx].isEnabled.toggle()
            try persist(list, for: gameID)
        }
        return list
    }

    @discardableResult
    public func update(_ cheat: CheatCode) throws -> [CheatCode] {
        var list = cheats(for: cheat.gameID)
        if let idx = list.firstIndex(where: { $0.id == cheat.id }) {
            list[idx] = cheat
            try persist(list, for: cheat.gameID)
        }
        return list
    }

    @discardableResult
    public func delete(id: UUID, gameID: UUID) throws -> [CheatCode] {
        var list = cheats(for: gameID)
        list.removeAll { $0.id == id }
        try persist(list, for: gameID)
        return list
    }

    public func setPreset(_ preset: CatalogCheat, enabled: Bool, for gameID: UUID) throws -> [CheatCode] {
        var list = cheats(for: gameID)
        let matches = list.indices.filter { preset.matches(list[$0].code) }
        if let first = matches.first {
            for index in matches { list[index].isEnabled = enabled && index == first }
        } else if enabled {
            list.append(CheatCode(gameID: gameID, name: preset.name, code: preset.code, format: preset.format))
        }
        try persist(list, for: gameID)
        return list
    }

    private func persist(_ list: [CheatCode], for gameID: UUID) throws {
        try paths.ensureDirectoriesExist()
        let data = try encoder.encode(list)
        try data.write(to: paths.cheatsFileURL(for: gameID), options: .atomic)
    }
}
