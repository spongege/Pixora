import CoreSpotlight
import UniformTypeIdentifiers
import PixoraCore

/// Keep a single writer while the UI can issue another library refresh during an indexing request.
@MainActor
final class LibrarySearchIndex {
    private static let domain = "com.pixora.handheld.games"
    private static let key = "pixora.searchIndex.v1"
    private let index = CSSearchableIndex.default()
    private var pending: [GameEntry]?
    private var working = false
    private var last = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
    private var verifiedThisLaunch = false

    func update(_ games: [GameEntry]) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        pending = games
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            while let next = pending {
                pending = nil
                do { try await publish(next) }
                catch { verifiedThisLaunch = false }
            }
        }
    }

    static func item(for game: GameEntry, id: String) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: .item)
        attributes.title = game.title
        attributes.contentDescription = game.system.displayName
        attributes.keywords = [game.system.shortName, game.system.displayName]
        let item = CSSearchableItem(uniqueIdentifier: id, domainIdentifier: Self.domain, attributeSet: attributes)
        item.expirationDate = .distantFuture
        return item
    }

    private func publish(_ games: [GameEntry]) async throws {
        var desired: [String: String] = [:]
        var changed: [CSSearchableItem] = []
        for game in games {
            guard let link = GameLaunchLink.url(for: game) else { continue }
            let id = link.absoluteString
            let signature = game.system.rawValue + "\n" + game.title
            desired[id] = signature
            guard !verifiedThisLaunch || last[id] != signature else { continue }
            let item = Self.item(for: game, id: id)
            changed.append(item)
        }
        let removed = last.keys.filter { desired[$0] == nil }
        // Remember in-flight additions so a force quit cannot strand a deleted game in Spotlight.
        if !changed.isEmpty {
            for item in changed where last[item.uniqueIdentifier] == nil { last[item.uniqueIdentifier] = "" }
            UserDefaults.standard.set(last, forKey: Self.key)
            try await index.indexSearchableItems(changed)
        }
        if !removed.isEmpty { try await index.deleteSearchableItems(withIdentifiers: removed) }
        if last != desired {
            last = desired
            UserDefaults.standard.set(last, forKey: Self.key)
        }
        verifiedThisLaunch = true
    }
}
