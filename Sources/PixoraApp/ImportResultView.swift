import SwiftUI
import UniformTypeIdentifiers
import PixoraCore

struct ImportResultView: View {
    let message: String
    @EnvironmentObject private var coordinator: AppCoordinator
    @State private var showDetails = false
    @State private var chooseFolder = false
    @State private var cheatsGame: GameEntry?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: coordinator.lastImport?.failed.isEmpty == false ? "exclamationmark.triangle" : "checkmark.circle")
                Text(message).font(.subheadline)
                Spacer()
                if coordinator.lastImport != nil {
                    Button("Details") { showDetails = true }
                }
                Button { coordinator.importBannerMessage = nil } label: { Image(systemName: "xmark") }
                    .accessibilityLabel("Dismiss")
            }
            if let game = coordinator.lastImport?.singlePlayableGame {
                ImportGameRow(game: game, onPlay: play, onCodes: { cheatsGame = $0 })
            }
        }
        .padding(12)
        .background(PixoraTheme.surfaceElevated)
        .sheet(isPresented: $showDetails) {
            NavigationStack {
                List {
                    if let summary = coordinator.lastImport {
                        ForEach(summary.failed.indices, id: \.self) { index in
                            let failure = summary.failed[index]
                            Label {
                                VStack(alignment: .leading) {
                                    Text(failure.fileName)
                                    Text(failure.reason).font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: { Image(systemName: "exclamationmark.triangle") }
                        }
                        if !summary.failed.isEmpty {
                            Button("Retry from a Folder…") { chooseFolder = true }
                        }
                        if !summary.imported.isEmpty {
                            Section("Added") {
                                ForEach(summary.imported) { game in
                                    ImportGameRow(game: game, onPlay: play, onCodes: { cheatsGame = $0 })
                                }
                            }
                        }
                        if !summary.duplicates.isEmpty {
                            Section("Already in Library") {
                                ForEach(summary.duplicates.indices, id: \.self) { index in
                                    ImportGameRow(game: summary.duplicates[index], onPlay: play, onCodes: { cheatsGame = $0 })
                                }
                            }
                        }
                    }
                }
                .fileImporter(isPresented: $chooseFolder, allowedContentTypes: [.folder]) { result in
                    if case .success(let url) = result { Task { await coordinator.importURLs([url]) } }
                }
                .navigationTitle("Import Results")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showDetails = false } } }
            }
            .sheet(item: Binding(get: { showDetails ? cheatsGame : nil }, set: { cheatsGame = $0 })) { game in
                CheatsView(game: game, isInGame: false)
            }
            #if os(macOS)
            .frame(minWidth: 460, minHeight: 320)
            #endif
        }
        .sheet(item: Binding(get: { showDetails ? nil : cheatsGame }, set: { cheatsGame = $0 })) { game in
            CheatsView(game: game, isInGame: false)
        }
    }

    private func play(_ game: GameEntry, _ resume: Bool) {
        showDetails = false
        Task {
            if resume { await coordinator.resumeLatestSave(for: game) }
            else { await coordinator.launchGame(game) }
        }
    }
}

private struct ImportGameRow: View {
    let game: GameEntry
    let onPlay: (GameEntry, Bool) -> Void
    let onCodes: (GameEntry) -> Void
    @EnvironmentObject private var coordinator: AppCoordinator
    @State private var readiness = GameReadiness.ready
    @State private var hasSave = false
    @State private var count = 0
    @State private var editionName: String?

    var body: some View {
        HStack(spacing: 10) {
            AtlasArtwork(system: game.system)
                .frame(width: 56, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 3) {
                Text(game.title).font(.headline).lineLimit(2)
                Text([game.system.shortName, editionName].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if count > 0 {
                    Button("\(count) catalog codes") { onCodes(game) }
                        .font(.caption).buttonStyle(.borderless)
                }
            }
            Spacer(minLength: 0)
            if coordinator.availableCores.contains(where: { $0.supportedSystems.contains(game.system) }) {
                Button(readiness == .ready ? (hasSave ? "Resume" : "Play") : "Repair") { onPlay(game, hasSave) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .task(id: game.id) {
            let paths = coordinator.paths
            readiness = await Task.detached { GameReadiness.check(game, paths: paths) }.value
            count = 0
            editionName = nil
            hasSave = await coordinator.saveManager.latestSaveState(for: game.id) != nil
            if let id = game.catalogFingerprint, let edition = ROMCatalog.edition(system: game.system, fingerprint: id) {
                editionName = String(edition.name.dropFirst(edition.title.count)).trimmingCharacters(in: .whitespaces)
                if editionName?.isEmpty == true { editionName = nil }
                count = ROMCatalog.cheatCount(for: edition)
            }
        }
    }
}
