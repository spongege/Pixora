import SwiftUI
import PixoraCore

struct SaveHistoryView: View {
    let game: GameEntry
    let startFromBattery: (SaveVersion) async -> Void
    let didRestoreState: () async -> Void

    @EnvironmentObject private var coordinator: AppCoordinator
    @State private var versions: [SaveVersion] = []
    @State private var selection: SaveVersion?
    @State private var message: String?
    @State private var loading = true
    @State private var restoring = false

    var body: some View {
        List {
            if let message { Text(message).font(.callout) }
            if loading {
                ProgressView()
            } else if versions.isEmpty {
                ContentUnavailableView("No earlier saves", systemImage: "clock.arrow.circlepath",
                                       description: Text("Versions appear when you replace or delete a save, or sync with another device."))
            } else {
                ForEach([SaveVersion.Kind.battery, .state], id: \.self) { kind in
                    let entries = versions.filter { $0.kind == kind }
                    if !entries.isEmpty {
                        Section(kind == .battery ? "In-game saves" : "Instant save states") {
                            ForEach(entries) { version in
                                Button { selection = version } label: {
                                    HStack(spacing: 12) {
                                        VersionPreview(version: version, game: game)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(version.label).font(.headline)
                                            Text(version.date.formatted(date: .abbreviated, time: .standard))
                                            Text([version.capturedFrom, PixoraTheme.formatBytes(Int64(version.size)),
                                                  String(version.id.prefix(8))].compactMap { $0 }.joined(separator: " · "))
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        .font(.caption)
                                        Spacer()
                                        Image(systemName: "arrow.counterclockwise")
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Restore this version")
                                .disabled(restoring)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Version History")
        .task { await refresh() }
        .confirmationDialog(selection?.kind == .battery ? "Restart from this in-game save?" : "Restore to a new slot?",
                            isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } }),
                            titleVisibility: .visible, presenting: selection) { version in
            Button(version.kind == .battery ? "Restore & Start Game" : "Create Restored Slot") {
                Task { await restore(version) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { version in
            Text(version.kind == .battery
                 ? "Pixora keeps the current cartridge save in history, then starts the game from the selected version."
                 : "Your current slots stay available. The restored copy includes the original preview.")
        }
    }

    private func refresh() async {
        do { versions = try await coordinator.saveManager.versions(for: game) }
        catch { message = error.localizedDescription }
        loading = false
    }

    private func restore(_ version: SaveVersion) async {
        guard !restoring else { return }
        restoring = true
        defer { restoring = false }
        if version.kind == .battery {
            await startFromBattery(version)
        } else {
            do {
                if let record = try await coordinator.saveManager.restore(version, for: game) {
                    await didRestoreState()
                    message = "Restored to manual slot \(record.slot)."
                }
            } catch { message = error.localizedDescription }
        }
    }
}

private struct VersionPreview: View {
    let version: SaveVersion
    let game: GameEntry
    @EnvironmentObject private var coordinator: AppCoordinator
    @State private var image: Data?

    var body: some View {
        ZStack {
            if let image { PlatformDataImage(data: image).scaledToFit() }
            else {
                AtlasArtwork(system: game.system, theme: .relayWorks)
                Image(systemName: version.kind == .battery ? "memorychip" : "camera.viewfinder")
                    .padding(4).background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4)).foregroundStyle(.white)
            }
        }
        .frame(width: 68, height: 46)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
        .task(id: version.id) {
            guard let url = try? await coordinator.saveManager.previewURL(for: version, game: game) else { return }
            let data = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
            if !Task.isCancelled { image = data }
        }
    }
}
