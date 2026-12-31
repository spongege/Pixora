import SwiftUI
import PixoraCore
import PixoraEmulation

/// Per-game Cheat Codes manager supporting Game Genie, Action Replay, GameShark, and Raw address codes.
struct CheatsView: View {
    let game: GameEntry
    let isInGame: Bool

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var session: EmulationSession

    @State private var cheats: [CheatCode] = []
    @State private var showAddSheet: Bool = false
    @State private var draftName: String = ""
    @State private var draftCode: String = ""
    @State private var draftFormat: CheatFormat = .gameGenie

    @State private var presets: [CatalogCheat] = []
    @State private var editionName: String?
    @State private var loaded = false
    @State private var showSaved = false
    @State private var search = ""
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            ZStack {
                PixoraTheme.canvasBackground.ignoresSafeArea()

                VStack {
                    Picker("Cheat source", selection: $showSaved) {
                        Text("Offline catalog").tag(false)
                        Text("My codes").tag(true)
                    }.pickerStyle(.segmented).padding(.horizontal)
                    if showSaved { savedList } else { presetList }
                }
            }
            .searchable(text: $search, prompt: "Find a code")
            .navigationTitle("Cheats • \(game.title)")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showAddSheet = true } label: {
                        Label("Add Cheat", systemImage: "plus")
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: game.id) {
                await reload()
                let paths = coordinator.paths
                let result = await Task.detached(priority: .userInitiated) { [game] in
                    let edition = ROMCatalog.edition(for: game, paths: paths)
                    return (edition?.name, edition.map { ROMCatalog.cheats(for: $0) } ?? [])
                }.value
                guard !Task.isCancelled else { return }
                editionName = result.0
                presets = result.1
                loaded = true
                if presets.isEmpty && !cheats.isEmpty { showSaved = true }
            }
            .alert("Could not save cheat", isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("OK") { saveError = nil }
            } message: { Text(saveError ?? "") }
            .sheet(isPresented: $showAddSheet) {
                addCheatForm
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 400)
        #endif
    }

    private var presetList: some View {
        List {
            Section(editionName ?? game.title) {
                if !loaded {
                    ProgressView()
                } else if presets.isEmpty {
                    Text(editionName == nil ? "No catalog match for this edition. You can still add a code manually." : "This edition is recognized. There are no bundled codes for it yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(presets.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { preset in
                        Toggle(isOn: Binding(get: {
                            cheats.contains { $0.isEnabled && preset.matches($0.code) }
                        }, set: { value in
                            Task { await setPreset(preset, enabled: value) }
                        })) {
                            VStack(alignment: .leading) {
                                Text(preset.name)
                                Text(preset.code).font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }.scrollContentBackground(.hidden)
    }

    @ViewBuilder private var savedList: some View {
        if cheats.isEmpty {

            VStack(spacing: 14) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 42))
                    .foregroundStyle(PixoraTheme.accentAmber)
                Text("No Cheat Codes")
                    .font(.headline)
                Text("Add Game Genie, Action Replay, or GameShark codes for \(game.title). Enabled codes apply immediately.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
                Button {
                    showAddSheet = true
                } label: {
                    Label("Add Cheat Code", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(PixoraTheme.accentAmber, in: Capsule())
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
            }
            .padding()
        } else {
            List {
                ForEach(cheats.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { cheat in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(cheat.name)
                                .font(.subheadline.weight(.semibold))
                            Text(cheat.code)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(PixoraTheme.accentAmber)
                            Text(cheat.format.displayName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { cheat.isEnabled },
                            set: { _ in Task { await toggleCheat(cheat) } }
                        ))
                        .labelsHidden()
                        .tint(PixoraTheme.accentMint)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            Task { await deleteCheat(cheat) }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }

    private var addCheatForm: some View {
        NavigationStack {
            Form {
                Section("Cheat Details") {
                    TextField("Name (e.g. Infinite Lives)", text: $draftName)
                    Picker("Format", selection: $draftFormat) {
                        ForEach(CheatFormat.allCases) { f in
                            Text(f.displayName).tag(f)
                        }
                    }
                    TextField("Code (e.g. SXIOPO or 82025840 0044)", text: $draftCode)
                        .font(.system(.body, design: .monospaced))
                        #if os(iOS)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        #endif
                }
                Section {
                    Text("Multi-line codes can be separated by '+' or spaces.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("New Cheat Code")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showAddSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task { await addCheat() }
                    }
                    .disabled(draftCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 280)
        #endif
    }

    private func reload() async {
        cheats = await coordinator.cheatStore.cheats(for: game.id)
    }

    private func setPreset(_ preset: CatalogCheat, enabled: Bool) async {
        do {
            cheats = try await coordinator.cheatStore.setPreset(preset, enabled: enabled, for: game.id)
            if isInGame { await session.reloadCheats() }
        } catch { saveError = error.localizedDescription }
    }

    private func addCheat() async {
        do {
            _ = try await coordinator.cheatStore.add(gameID: game.id, name: draftName, code: draftCode, format: draftFormat)
        } catch {
            saveError = error.localizedDescription
            return
        }
        showSaved = true
        draftName = ""
        draftCode = ""
        showAddSheet = false
        await reload()
        if isInGame { await session.reloadCheats() }
    }

    private func toggleCheat(_ cheat: CheatCode) async {
        do {
            cheats = try await coordinator.cheatStore.toggle(id: cheat.id, gameID: game.id)
            if isInGame { await session.reloadCheats() }
        } catch { saveError = error.localizedDescription }
    }

    private func deleteCheat(_ cheat: CheatCode) async {
        do {
            cheats = try await coordinator.cheatStore.delete(id: cheat.id, gameID: game.id)
            if isInGame { await session.reloadCheats() }
        } catch { saveError = error.localizedDescription }
    }
}
