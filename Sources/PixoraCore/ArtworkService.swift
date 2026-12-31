import Foundation

/// Preview candidate returned by online box-art title search.
public struct ArtworkSearchCandidate: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let imageData: Data

    public init(id: String = UUID().uuidString, title: String, imageData: Data) {
        self.id = id
        self.title = title
        self.imageData = imageData
    }
}

/// Zero-config automatic box art fetcher with custom-title search, local caching, and offline fallback.
public struct ArtworkService: Sendable {
    private let store: LibraryStore
    private let session: URLSession

    public init(store: LibraryStore) {
        self.store = store
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        self.session = URLSession(configuration: cfg)
    }

    /// Attempts to fetch and persist official No-Intro box artwork for a single game.
    @discardableResult
    public func fetchArtworkIfNeeded(for game: GameEntry, force: Bool = false) async -> Bool {
        if !force, game.artworkFileName != nil { return true }
        guard let collection = game.system.artworkCollectionName else { return false }

        let candidates = candidateFileNames(for: game)
        for name in candidates {
            guard let url = buildThumbnailURL(collection: collection, fileName: name) else { continue }
            do {
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse,
                      http.statusCode == 200,
                      data.count > 128,
                      isValidPNG(data) else {
                    continue
                }
                _ = try await store.updateArtwork(id: game.id, imageData: data, fileExtension: "png")
                return true
            } catch {
                continue
            }
        }
        return false
    }

    /// Searches online No-Intro / Redump box art using a custom user-entered title query.
    public func searchArtwork(query: String, system: ConsoleSystem) async -> [ArtworkSearchCandidate] {
        guard let collection = system.artworkCollectionName else { return [] }
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return [] }

        var sanitized = clean
        for ch in ["&", "*", "/", ":", "`", "<", ">", "?", "\\", "|"] {
            sanitized = sanitized.replacingOccurrences(of: ch, with: "_")
        }

        let variants = [
            sanitized,
            "\(sanitized) (USA)",
            "\(sanitized) (USA, Europe)",
            "\(sanitized) (World)",
            "\(sanitized) (Europe)",
            "\(sanitized) (Japan)"
        ]

        var results: [ArtworkSearchCandidate] = []
        var seen = Set<String>()
        for variant in variants {
            guard !seen.contains(variant),
                  let url = buildThumbnailURL(collection: collection, fileName: variant) else { continue }
            seen.insert(variant)
            do {
                let (data, response) = try await session.data(from: url)
                if let http = response as? HTTPURLResponse,
                   http.statusCode == 200,
                   data.count > 128,
                   isValidPNG(data) {
                    results.append(ArtworkSearchCandidate(id: variant, title: variant, imageData: data))
                }
            } catch {
                continue
            }
        }
        return results
    }

    /// Fetches missing cover art for all games in the library concurrently (bounded).
    @discardableResult
    public func fetchMissingArtwork(for games: [GameEntry]) async -> Int {
        let missing = games.filter { $0.artworkFileName == nil && $0.system.artworkCollectionName != nil }
        var fetched = 0
        for game in missing {
            if await fetchArtworkIfNeeded(for: game, force: false) {
                fetched += 1
            }
        }
        return fetched
    }

    private func candidateFileNames(for game: GameEntry) -> [String] {
        var names: [String] = []
        let originalStem = (game.originalFileName as NSString).deletingPathExtension
        let clean = game.title

        let sanitize: (String) -> String = { raw in
            var s = raw
            for ch in ["&", "*", "/", ":", "`", "<", ">", "?", "\\", "|"] {
                s = s.replacingOccurrences(of: ch, with: "_")
            }
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if let key = game.catalogFingerprint, let edition = ROMCatalog.edition(system: game.system, fingerprint: key) {
            let exact = sanitize(edition.name)
            let base = exact.replacingOccurrences(of: #" \(Rev [^)]+\)$"#, with: "", options: .regularExpression)
            return base == exact ? [exact] : [exact, base]
        }

        // 1. Exact original No-Intro filename stem (highest match rate when ROM keeps region tags)
        let origSanitized = sanitize(originalStem)
        if !origSanitized.isEmpty { names.append(origSanitized) }

        // 2. Clean title with common region suffixes
        let base = sanitize(clean)
        if !base.isEmpty {
            let suffixes = [
                " (USA)",
                " (USA, Europe)",
                " (World)",
                " (Europe)",
                " (Japan)",
                ""
            ]
            for sfx in suffixes {
                let candidate = base + sfx
                if !names.contains(candidate) {
                    names.append(candidate)
                }
            }
        }
        return names
    }

    private func buildThumbnailURL(collection: String, fileName: String) -> URL? {
        guard let encodedSys = collection.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let encodedFile = "\(fileName).png".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
            return nil
        }
        return URL(string: "https://thumbnails.libretro.com/\(encodedSys)/Named_Boxarts/\(encodedFile)")
    }

    private func isValidPNG(_ data: Data) -> Bool {
        data.count >= 8 &&
        data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47
    }
}
