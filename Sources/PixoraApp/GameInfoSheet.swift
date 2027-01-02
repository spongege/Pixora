import SwiftUI
import PixoraCore
import PixoraEmulation

/// Detailed ROM metadata, core assignment, and play statistics sheet.
struct GameInfoSheet: View {
    let game: GameEntry

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var coordinator: AppCoordinator

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 16) {
                        CartridgeCoverView(game: game, artworkURL: coordinator.paths.artworkURL(for: game))
                            .aspectRatio(CGFloat(game.system.coverAspectRatio), contentMode: .fit)
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 12))

                        VStack(alignment: .leading, spacing: 5) {
                            Text(game.title)
                                .font(.headline)
                            Text("\(game.system.displayName) (\(game.system.releaseYear))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let core = coordinator.coreRegistry.cores(for: game.system).first {
                                Text("Core: \(core.displayName)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(PixoraTheme.accentMint)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Launch Readiness") { GameRepairControls(game: game) }
                Section("Play Statistics") {
                    if let url = GameLaunchLink.url(for: game) {
                        ShareLink(item: url) { Label("Share Game Shortcut", systemImage: "link") }
                    }
                    LabeledContent("Total Play Time", value: PixoraTheme.formatPlayTime(game.playTimeSeconds))
                    LabeledContent("Added", value: game.dateAdded.formatted(date: .abbreviated, time: .shortened))
                    if let last = game.lastPlayedAt {
                        LabeledContent("Last Played", value: last.formatted(date: .abbreviated, time: .shortened))
                    }
                }

                Section("ROM Technical Info") {
                    LabeledContent("Original File", value: game.originalFileName)
                    LabeledContent("File Size", value: PixoraTheme.formatBytes(game.fileSizeBytes))
                    if let header = game.internalHeaderTitle {
                        LabeledContent("Header Title", value: header)
                    }
                    if let mapper = game.mapperInfo {
                        LabeledContent("Hardware / Mapper", value: mapper)
                    }
                    if let crc = game.crc32 {
                        LabeledContent("CRC32") {
                            Text(crc).font(.caption.monospaced()).textSelection(.enabled)
                        }
                    }
                    LabeledContent("SHA-256") {
                        Text(String(game.sha256.prefix(20)) + "…")
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("Game Info")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 420)
        #endif
    }
}
