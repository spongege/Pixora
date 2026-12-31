import SwiftUI
import PixoraCore

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Visual design tokens for Pixora's modern retro-handheld interface.
enum PixoraTheme {
    static let canvasBackground = Color(red: 0.06, green: 0.07, blue: 0.09)
    static let surfaceElevated  = Color(red: 0.11, green: 0.125, blue: 0.16)
    static let surfaceCard      = Color(red: 0.14, green: 0.16, blue: 0.21)
    static let bezelDark        = Color(red: 0.03, green: 0.035, blue: 0.045)
    static let accentAmber      = Color(red: 0.96, green: 0.68, blue: 0.24)
    static let accentMint       = Color(red: 0.28, green: 0.84, blue: 0.62)

    static func accent(for system: ConsoleSystem) -> Color {
        let (r, g, b) = system.accentRGB
        return Color(red: r, green: g, blue: b)
    }

    static func formatPlayTime(_ seconds: Double) -> String {
        let totalMinutes = Int(seconds / 60.0)
        if totalMinutes < 1 { return "New" }
        if totalMinutes < 60 { return "\(totalMinutes)m" }
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        return mins == 0 ? "\(hours)h" : "\(hours)h \(mins)m"
    }

    static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// Cross-platform helper to build a SwiftUI Image from raw image data (PNG/JPEG).
struct PlatformDataImage: View {
    let data: Data

    var body: some View {
        #if os(macOS)
        if let nsImage = NSImage(data: data) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.none)
        } else {
            Color.black
        }
        #else
        if let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage)
                .resizable()
                .interpolation(.none)
        } else {
            Color.black
        }
        #endif
    }
}

/// Displays either a user-supplied cover image or a procedurally styled retro cartridge card.
struct CartridgeCoverView: View {
    let game: GameEntry
    let artworkURL: URL?

    var body: some View {
        ZStack {
            if let url = artworkURL, let data = try? Data(contentsOf: url) {
                PlatformDataImage(data: data)
                    .scaledToFill()
            } else {
                proceduralCartridge
            }
        }
        .clipped()
    }

    private var proceduralCartridge: some View {
        let accent = PixoraTheme.accent(for: game.system)
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [
                    accent.opacity(0.85),
                    accent.opacity(0.38),
                    PixoraTheme.canvasBackground
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            AtlasArtwork(system: game.system, alignment: .trailing)
            LinearGradient(colors: [.clear, .black.opacity(0.76)], startPoint: .center, endPoint: .bottom)

            // Molded grooves at the top edge.
            VStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { _ in
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                        .frame(height: 3)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(game.system.shortName)
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.45))
                        .foregroundStyle(.white)
                        .clipShape(Capsule())

                    Spacer()

                    if game.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(PixoraTheme.accentAmber)
                    }
                }

                Spacer()

                Text(game.title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .shadow(color: .black.opacity(0.6), radius: 2, y: 1)

                if let mapper = game.mapperInfo {
                    Text(mapper)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .lineLimit(1)
                }
            }
            .padding(12)
        }
    }
}
