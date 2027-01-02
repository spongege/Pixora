import SwiftUI
import UniformTypeIdentifiers
import PixoraCore

struct GameRepairControls: View {
    let game: GameEntry
    var onReady: (() -> Void)? = nil
    @EnvironmentObject private var coordinator: AppCoordinator
    @State private var readiness: GameReadiness?
    @State private var picking = false
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let readiness {
                Label(readiness.message, systemImage: readiness == .ready ? "checkmark.circle" : "wrench.and.screwdriver")
                if readiness != .ready {
                    Button(readiness == .diskFirmware ? "Choose FDS BIOS…" : "Locate Original…") { picking = true }
                        .disabled(busy)
                } else if let onReady {
                    Button("Continue to Game", action: onReady)
                }
            }
            if busy || readiness == nil { ProgressView().controlSize(.small) }
            if let error { Text(error).font(.caption).foregroundStyle(.secondary) }
        }
        .task(id: game.id) { await refresh() }
        .fileImporter(isPresented: $picking, allowedContentTypes: types) { result in
            guard case .success(let url) = result, let issue = readiness else { return }
            Task {
                busy = true
                defer { busy = false }
                do {
                    if issue == .diskFirmware {
                        try GameReadiness.installDiskFirmware(from: url, paths: coordinator.paths)
                    } else {
                        try await coordinator.importer.repair(game, from: url)
                    }
                    error = nil
                } catch let failure { error = failure.localizedDescription }
                await refresh()
            }
        }
    }

    private var types: [UTType] {
        if case .discFile = readiness { return [.folder] }
        return [.item]
    }

    private func refresh() async {
        let paths = coordinator.paths
        readiness = await Task.detached { GameReadiness.check(game, paths: paths) }.value
    }
}
