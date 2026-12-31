import SwiftUI
import PixoraCore
import PixoraEmulation

/// Per-game emulation, video, core, and custom collection settings sheet.
struct GameSettingsSheet: View {
    let game: GameEntry

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var coordinator: AppCoordinator

    @State private var overrides: GameOverrides
    @State private var collections: [String]
    @State private var newCollectionName: String = ""

    init(game: GameEntry) {
        self.game = game
        _overrides = State(initialValue: game.overrides ?? GameOverrides())
        _collections = State(initialValue: game.collections ?? [])
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Display Overrides (Leave Default to Inherit Global)") {
                    Picker("Video Filter", selection: $overrides.videoFilter) {
                        Text("Global Default").tag(VideoFilter?.none)
                        ForEach(VideoFilter.allCases) { f in
                            Text(f.displayName).tag(Optional(f))
                        }
                    }

                    Picker("Aspect Ratio", selection: $overrides.aspectMode) {
                        Text("Global Default").tag(AspectMode?.none)
                        ForEach(AspectMode.allCases) { m in
                            Text(m.displayName).tag(Optional(m))
                        }
                    }

                    if game.system == .gb {
                        Picker("DMG Palette", selection: $overrides.dmgPalette) {
                            Text("Global Default").tag(DMGPalette?.none)
                            ForEach(DMGPalette.allCases) { p in
                                Text(p.displayName).tag(Optional(p))
                            }
                        }
                    }

                    if game.system == .nds {
                        Picker("DS Screen Layout", selection: $overrides.dsScreenLayout) {
                            Text("Global Default").tag(DSScreenLayout?.none)
                            ForEach(DSScreenLayout.allCases) { l in
                                Text(l.displayName).tag(Optional(l))
                            }
                        }
                    }
                }

                Section("Emulation & Core") {
                    Picker("Fast-Forward Speed", selection: $overrides.fastForwardMultiplier) {
                        Text("Global Default").tag(Int?.none)
                        Text("2x").tag(Optional(2))
                        Text("3x").tag(Optional(3))
                        Text("4x").tag(Optional(4))
                        Text("8x").tag(Optional(8))
                    }

                    Picker("Auto-Load Latest State", selection: $overrides.autoLoadOnLaunch) {
                        Text("Global Default").tag(Bool?.none)
                        Text("Always Auto-Load").tag(Optional(true))
                        Text("Always Boot Fresh").tag(Optional(false))
                    }

                    let cores = coordinator.coreRegistry.cores(for: game.system)
                    if cores.count > 1 {
                        Picker("Emulation Core", selection: $overrides.preferredCoreID) {
                            Text("Automatic (Best Bundled)").tag(String?.none)
                            ForEach(cores) { c in
                                Text(c.displayName).tag(Optional(c.id))
                            }
                        }
                    }
                }

                Section("Collections / Playlists") {
                    let allExisting = Array(Set(coordinator.allCollections + collections)).sorted()
                    if !allExisting.isEmpty {
                        ForEach(allExisting, id: \.self) { col in
                            let included = collections.contains(col)
                            Button {
                                if included {
                                    collections.removeAll { $0 == col }
                                } else {
                                    collections.append(col)
                                }
                            } label: {
                                HStack {
                                    Image(systemName: included ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(included ? PixoraTheme.accentMint : .secondary)
                                    Text(col)
                                        .foregroundStyle(.primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack {
                        TextField("New collection (e.g. RPGs, Favorites)", text: $newCollectionName)
                        Button("Add") {
                            let trimmed = newCollectionName.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty && !collections.contains(trimmed) {
                                collections.append(trimmed)
                            }
                            newCollectionName = ""
                        }
                        .disabled(newCollectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                if !overrides.isEmpty {
                    Section {
                        Button("Reset Overrides to Global Defaults", role: .destructive) {
                            overrides = GameOverrides()
                        }
                    }
                }
            }
            .navigationTitle("Game Settings")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            await coordinator.updateGameSettings(game, overrides: overrides, collections: collections)
                            dismiss()
                        }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }
}
