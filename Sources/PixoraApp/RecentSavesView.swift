import SwiftUI
import PixoraCore

struct RecentSavesView: View {
    @EnvironmentObject private var coordinator: AppCoordinator

    var body: some View {
        if !coordinator.recentSaves.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Continue Playing").font(.headline)
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(coordinator.recentSaves, id: \.state.id) { checkpoint in
                            let game = checkpoint.game
                            let state = checkpoint.state
                            Button {
                                Task { await coordinator.launchGame(game, resumeRecord: state) }
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    ZStack(alignment: .bottomTrailing) {
                                        RoundedRectangle(cornerRadius: 9).fill(PixoraTheme.bezelDark)
                                        if let name = state.thumbnailFileName {
                                            let file = coordinator.paths.saveStateDirectory(for: game.id).appendingPathComponent(name)
                                            CheckpointImage(url: file)
                                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        } else {
                                            CartridgeCoverView(game: game, artworkURL: coordinator.paths.artworkURL(for: game))
                                        }
                                        Image(systemName: "play.fill")
                                            .font(.caption).padding(7)
                                            .background(.black.opacity(0.75), in: Circle()).padding(6)
                                    }
                                    .frame(width: 162, height: 94)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    Text(game.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(state.updatedAt, style: .relative).font(.caption).foregroundStyle(.secondary)
                                }
                                .frame(width: 162, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Resume \(game.title), \(state.label)")
                            .help("\(game.system.shortName) · \(state.label)")
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

private struct CheckpointImage: View {
    let url: URL
    @State private var data: Data?

    var body: some View {
        Group {
            if let data { PlatformDataImage(data: data).scaledToFit() }
        }
        .task(id: url) {
            let image = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
            if !Task.isCancelled { data = image }
        }
    }
}
