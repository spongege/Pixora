import Foundation

/// Content-based links continue to work after renaming a game or importing it on another device.
public enum GameLaunchLink {
    public static func url(for game: GameEntry) -> URL? {
        guard validDigest(game.sha256) else { return nil }
        return URL(string: "pixora://play/\(game.sha256.lowercased())")
    }

    public static func digest(from url: URL) -> String? {
        guard url.scheme?.lowercased() == "pixora", url.host?.lowercased() == "play",
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        let digest = String(url.path.dropFirst())
        return validDigest(digest) ? digest.lowercased() : nil
    }

    private static func validDigest(_ string: String) -> Bool {
        string.utf8.count == 64 && string.utf8.allSatisfy {
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }
    }
}
