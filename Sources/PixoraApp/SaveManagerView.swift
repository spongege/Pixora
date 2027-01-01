import SwiftUI
import UniformTypeIdentifiers
import PixoraCore
import PixoraEmulation

/// Raw binary FileDocument wrapper for exporting `.sav` battery RAM files across macOS and iPhone.
struct BatterySaveExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Manages both In-Game Battery RAM (.sav) and Instant Save States (.pxstate) with thumbnails & slot protection.
struct SaveManagerView: View {
    let game: GameEntry
    let isInGame: Bool

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var session: EmulationSession

    @State private var states: [SaveStateRecord] = []
    @State private var batteryInfo: BatterySaveInfo?
    @State private var showImportBattery: Bool = false
    @State private var showImportState: Bool = false
    @State private var exportDocument: BatterySaveExportDocument?
    @State private var exportDefaultName: String = "save.sav"
    @State private var showExportDoc: Bool = false
    @State private var renamingState: SaveStateRecord?
    @State private var renameDraft: String = ""
    @State private var confirmDeleteBattery: Bool = false
    @State private var localMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                PixoraTheme.canvasBackground.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if let msg = localMessage {
                            HStack {
                                Image(systemName: "info.circle.fill")
                                    .foregroundStyle(PixoraTheme.accentAmber)
                                Text(msg).font(.footnote)
                                Spacer()
                            }
                            .padding(12)
                            .background(PixoraTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12))
                        }

                        if game.system.supportsBatterySave {
                            batterySaveSection
                        }

                        NavigationLink {
                            SaveHistoryView(game: game) { version in
                                dismiss()
                                await coordinator.launchGame(game, batteryVersion: version)
                            } didRestoreState: {
                                await reload()
                                await coordinator.refreshLibrary()
                            }
                        } label: {
                            Label("Version History", systemImage: "clock.arrow.circlepath")
                        }
                        .buttonStyle(.bordered)
                        instantSaveStatesSection
                    }
                    .padding()
                }
            }
            .navigationTitle("Saves • \(game.title)")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if isInGame {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            Task { await createNewManualSlot() }
                        } label: {
                            Label("New Save State", systemImage: "plus.square.fill")
                        }
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { Task { await reload() } }
            .fileImporter(
                isPresented: $showImportBattery,
                allowedContentTypes: [.data, .item],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task {
                        do {
                            try await coordinator.saveManager.importBatterySave(from: url, for: game)
                            localMessage = "Imported in-game .sav file."
                            await reload()
                        } catch {
                            localMessage = error.localizedDescription
                        }
                    }
                }
            }
            .background(
                Color.clear.fileImporter(
                    isPresented: $showImportState,
                    allowedContentTypes: [.data, .item],
                    allowsMultipleSelection: false
                ) { result in
                    if case .success(let urls) = result, let url = urls.first {
                        Task {
                            do {
                                let rec = try await coordinator.saveManager.importStateEnvelope(from: url, for: game)
                                localMessage = "Imported save state as \(rec.label)."
                                await reload()
                            } catch {
                                localMessage = error.localizedDescription
                            }
                        }
                    }
                }
            )
            .fileExporter(
                isPresented: $showExportDoc,
                document: exportDocument,
                contentType: .data,
                defaultFilename: exportDefaultName
            ) { result in
                if case .success = result {
                    localMessage = "Exported \(exportDefaultName)"
                }
            }
            .alert("Rename Save State", isPresented: Binding(
                get: { renamingState != nil },
                set: { if !$0 { renamingState = nil } }
            )) {
                TextField("Label", text: $renameDraft)
                Button("Save") {
                    if let target = renamingState {
                        Task {
                            _ = try? await coordinator.saveManager.renameState(record: target, newLabel: renameDraft)
                            await reload()
                        }
                    }
                    renamingState = nil
                }
                Button("Cancel", role: .cancel) { renamingState = nil }
            }
            .confirmationDialog("Delete In-Game Battery Save?", isPresented: $confirmDeleteBattery) {
                Button("Delete .sav File", role: .destructive) {
                    Task {
                        do { try await coordinator.saveManager.deleteBatterySave(for: game) }
                        catch { localMessage = error.localizedDescription }
                        await reload()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Removes the current .sav file. You can recover it from Version History.")
            }
        }
    }

    // MARK: - In-Game Battery Save Section

    private var batterySaveSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("IN-GAME BATTERY SAVE (.SAV)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)

            HStack(spacing: 14) {
                Image(systemName: (batteryInfo?.exists == true) ? "memorychip.fill" : "memorychip")
                    .font(.title2)
                    .foregroundStyle((batteryInfo?.exists == true) ? PixoraTheme.accentMint : .secondary)

                VStack(alignment: .leading, spacing: 3) {
                    if let info = batteryInfo, info.exists {
                        Text("Battery RAM Active (\(PixoraTheme.formatBytes(info.sizeBytes)))")
                            .font(.subheadline.weight(.semibold))
                        if let mod = info.modifiedAt {
                            Text("Updated \(mod.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("No Battery Save File Yet")
                            .font(.subheadline.weight(.medium))
                        Text("In-game saves are persisted automatically.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }

            HStack(spacing: 10) {
                Button {
                    showImportBattery = true
                } label: {
                    Label("Import .sav", systemImage: "square.and.arrow.down")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)

                if batteryInfo?.exists == true {
                    Button {
                        Task {
                            if let data = await coordinator.saveManager.loadBatterySave(for: game) {
                                exportDocument = BatterySaveExportDocument(data: data)
                                exportDefaultName = "\(game.title).sav"
                                showExportDoc = true
                            }
                        }
                    } label: {
                        Label("Export .sav", systemImage: "square.and.arrow.up")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        confirmDeleteBattery = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(14)
        .background(PixoraTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Instant Save States Section

    private var instantSaveStatesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("INSTANT SAVE STATES (.PXSTATE)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    showImportState = true
                } label: {
                    Label("Import", systemImage: "square.and.arrow.down")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                if isInGame {
                    Button {
                        Task { await createNewManualSlot() }
                    } label: {
                        Label("Save New Slot", systemImage: "plus")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PixoraTheme.accentAmber)
                    .foregroundStyle(.black)
                }
            }

            if states.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "camera.viewfinder")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("No Save States Yet")
                        .font(.subheadline.weight(.semibold))
                    Text(isInGame
                         ? "Tap Save New Slot or use Quick Save to freeze this exact moment."
                         : "Launch the game to create instant save states with screenshots.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(28)
                .background(PixoraTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 14)],
                    spacing: 14
                ) {
                    ForEach(states) { record in
                        SaveStateCard(
                            record: record,
                            thumbnailURL: coordinator.paths.saveStateDirectory(for: record.gameID)
                                .appendingPathComponent(record.thumbnailFileName ?? ""),
                            hasThumbnail: record.thumbnailFileName != nil,
                            isInGame: isInGame,
                            onLoad: { Task { await loadRecord(record) } },
                            onOverwrite: { Task { await overwriteRecord(record) } },
                            onToggleLock: { Task { await toggleLock(record) } },
                            onRename: {
                                renameDraft = record.label
                                renamingState = record
                            },
                            onExport: {
                                Task {
                                    if let data = try? await coordinator.saveManager.exportStateEnvelope(record) {
                                        exportDocument = BatterySaveExportDocument(data: data)
                                        exportDefaultName = "\(game.title)_\(record.label).pxstate"
                                        showExportDoc = true
                                    }
                                }
                            },
                            onDelete: { Task { await deleteRecord(record) } }
                        )
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func reload() async {
        batteryInfo = await coordinator.saveManager.batterySaveInfo(for: game)
        states = await coordinator.saveManager.listSaveStates(for: game.id)
    }

    private func createNewManualSlot() async {
        let nextSlot = await coordinator.saveManager.nextAvailableManualSlot(for: game.id)
        do {
            _ = try await session.saveState(slot: nextSlot, label: "Slot \(nextSlot)")
            coordinator.haptics.triggerActionConfirm()
            localMessage = "Saved to Slot \(nextSlot)."
            await reload()
        } catch {
            localMessage = error.localizedDescription
        }
    }

    private func overwriteRecord(_ record: SaveStateRecord) async {
        do {
            _ = try await session.saveState(slot: record.slot, label: record.label)
            coordinator.haptics.triggerActionConfirm()
            localMessage = "Updated \(record.label)."
            await reload()
        } catch {
            localMessage = error.localizedDescription
        }
    }

    private func loadRecord(_ record: SaveStateRecord) async {
        if isInGame {
            do {
                try await session.loadState(record)
                coordinator.haptics.triggerActionConfirm()
                session.resume()
                dismiss()
            } catch {
                localMessage = error.localizedDescription
            }
        } else {
            dismiss()
            await coordinator.launchGame(game, resumeRecord: record)
        }
    }

    private func toggleLock(_ record: SaveStateRecord) async {
        _ = try? await coordinator.saveManager.toggleLock(record: record)
        await reload()
    }

    private func deleteRecord(_ record: SaveStateRecord) async {
        do {
            try await coordinator.saveManager.deleteState(record, for: game)
            await reload()
        } catch {
            localMessage = error.localizedDescription
        }
    }
}

private struct SaveStateCard: View {
    let record: SaveStateRecord
    let thumbnailURL: URL
    let hasThumbnail: Bool
    let isInGame: Bool
    let onLoad: () -> Void
    let onOverwrite: () -> Void
    let onToggleLock: () -> Void
    let onRename: () -> Void
    let onExport: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if hasThumbnail, let data = try? Data(contentsOf: thumbnailURL) {
                        PlatformDataImage(data: data)
                            .scaledToFit()
                            .frame(maxWidth: .infinity)
                            .background(Color.black)
                    } else {
                        Rectangle()
                            .fill(Color.black.opacity(0.6))
                            .overlay(
                                Image(systemName: "photo")
                                    .foregroundStyle(.secondary)
                            )
                    }
                }
                .frame(height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 10))

                HStack(spacing: 4) {
                    if record.isAutoSave {
                        slotBadge("AUTO", color: .blue)
                    } else if record.isQuickSave {
                        slotBadge("QUICK", color: PixoraTheme.accentAmber)
                    }
                    if record.isLocked {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .padding(5)
                            .background(Color.black.opacity(0.75), in: Circle())
                            .foregroundStyle(PixoraTheme.accentAmber)
                    }
                }
                .padding(6)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(record.label)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(record.updatedAt.formatted(date: .abbreviated, time: .shortened)) • \(PixoraTheme.formatBytes(record.sizeBytes))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Button(action: onLoad) {
                    Label(isInGame ? "Load" : "Resume", systemImage: "play.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(PixoraTheme.accentMint)
                .foregroundStyle(.black)

                if isInGame && !record.isLocked && !record.isAutoSave {
                    Button(action: onOverwrite) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .help("Overwrite Slot")
                }

                Menu {
                    Button(action: onToggleLock) {
                        Label(record.isLocked ? "Unlock State" : "Lock State",
                              systemImage: record.isLocked ? "lock.open" : "lock")
                    }
                    Button(action: onRename) {
                        Label("Rename", systemImage: "pencil")
                    }
                    Button(action: onExport) {
                        Label("Export .pxstate", systemImage: "square.and.arrow.up")
                    }
                    if !record.isLocked {
                        Divider()
                        Button(role: .destructive, action: onDelete) {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.subheadline)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .background(PixoraTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.white.opacity(0.07), lineWidth: 1)
        )
    }

    private func slotBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .black, design: .monospaced))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(color.opacity(0.9), in: Capsule())
            .foregroundStyle(.black)
    }
}
