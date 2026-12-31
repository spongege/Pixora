import SwiftUI
import UniformTypeIdentifiers
import PixoraCore
import PixoraEmulation
import PixoraInput

/// Cross-platform settings view for Video, DMG Palettes, Audio, Saves, Rewind, Controls, Bundled Cores, and Wi-Fi Transfer.
struct SettingsView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var controllerManager: GameControllerManager

    @State private var showCoreImporter: Bool = false
    @State private var showWiFiSheet: Bool = false

    var body: some View {
        Form {
            Section("Video & Shaders") {
                Picker("Shader Filter", selection: $settings.videoFilter) {
                    ForEach(VideoFilter.allCases) { filter in
                        Text(filter.displayName).tag(filter)
                    }
                }
                Picker("Aspect Mode", selection: $settings.aspectMode) {
                    ForEach(AspectMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Picker("Game Boy (DMG) Palette", selection: $settings.dmgPalette) {
                    ForEach(DMGPalette.allCases) { palette in
                        Text(palette.displayName).tag(palette)
                    }
                }
                Picker("Nintendo DS Screen Layout", selection: $settings.dsScreenLayout) {
                    ForEach(DSScreenLayout.allCases) { layout in
                        Text(layout.displayName).tag(layout)
                    }
                }
                Toggle("Show Performance HUD (FPS / Frame Time)", isOn: $settings.showPerformanceHUD)
            }

            Section("Audio") {
                Toggle("Mute Audio", isOn: $settings.isMuted)
                HStack {
                    Text("Output Volume")
                    Slider(value: $settings.audioVolume, in: 0...1)
                    Text("\(Int(settings.audioVolume * 100))%")
                        .font(.caption.monospacedDigit())
                        .frame(width: 38, alignment: .trailing)
                }
                #if os(iOS)
                Toggle("Respect iPhone Silent Switch", isOn: $settings.respectSilentSwitch)
                Toggle("Mix With Background Music (Spotify / Podcasts)", isOn: $settings.mixWithBackgroundAudio)
                #endif
            }

            Section("Emulation, Saves & Library") {
                Picker("Fast-Forward Speed", selection: $settings.fastForwardMultiplier) {
                    Text("2x").tag(2)
                    Text("3x").tag(3)
                    Text("4x").tag(4)
                    Text("8x").tag(8)
                }
                Toggle("Enable Instant Rewind Buffer", isOn: $settings.rewindEnabled)
                Toggle("Auto-Save State on Exit / Background", isOn: $settings.autoSaveOnExit)
                Toggle("Auto-Load Latest State on Launch", isOn: $settings.autoLoadOnLaunch)
                Toggle("Auto-Fetch Cover Artwork on Import", isOn: $settings.autoFetchArtwork)

                Button {
                    Task { await coordinator.fetchAllMissingArtwork() }
                } label: {
                    HStack {
                        Label("Fetch Missing Box Art Now", systemImage: "photo.on.rectangle.angled")
                        if coordinator.isFetchingArtwork {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(coordinator.isFetchingArtwork || coordinator.games.isEmpty)
            }

            Section("Controllers, Remapping & Handheld Skins") {
                NavigationLink {
                    ControlsRemapView()
                } label: {
                    HStack {
                        Label("Controller Remapping, P1–P4 & Skins", systemImage: "gamecontroller.fill")
                        Spacer()
                        Text(controllerManager.connectedControllers.isEmpty
                             ? settings.controllerSkinTheme.displayName
                             : "\(controllerManager.connectedControllers.count) Connected")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                #if os(iOS)
                Toggle("Touch Button Haptics", isOn: $settings.hapticsEnabled)
                HStack {
                    Text("Virtual Pad Opacity")
                    Slider(value: $settings.virtualPadOpacity, in: 0.35...1.0)
                    Text("\(Int(settings.virtualPadOpacity * 100))%")
                        .font(.caption.monospacedDigit())
                        .frame(width: 38, alignment: .trailing)
                }
                HStack {
                    Text("Virtual Pad Size")
                    Slider(value: $settings.virtualPadScale, in: 0.8...1.25)
                    Text("\(Int(settings.virtualPadScale * 100))%")
                        .font(.caption.monospacedDigit())
                        .frame(width: 38, alignment: .trailing)
                }
                #endif
            }

            Section("Cross-Device Sync & Backups") {
                NavigationLink {
                    SyncBackupView()
                } label: {
                    HStack {
                        Label("iCloud Drive / Folder Sync & Backup", systemImage: "icloud.and.arrow.up")
                        Spacer()
                        Text(settings.syncFolderDisplayName ?? "Off")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Zero-Config Bundled Cores") {
                ForEach(ConsoleSystem.allCases) { sys in
                    let installed = coordinator.availableCores.filter { $0.supportedSystems.contains(sys) }
                    HStack {
                        Circle()
                            .fill(PixoraTheme.accent(for: sys))
                            .frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sys.displayName)
                            if let primary = installed.first {
                                Text(primary.displayName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Run scripts/build-cores.sh to bundle core")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                        Spacer()
                        Text(installed.isEmpty ? "Unbuilt" : "Ready")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background((installed.isEmpty ? Color.orange : PixoraTheme.accentMint).opacity(0.2), in: Capsule())
                            .foregroundStyle(installed.isEmpty ? Color.orange : PixoraTheme.accentMint)
                    }
                }

                #if os(macOS)
                Button {
                    showCoreImporter = true
                } label: {
                    Label("Add Custom Override Core (.dylib)...", systemImage: "cpu")
                }
                #endif
            }

            Section("ROM Import & Storage") {
                Button {
                    showWiFiSheet = true
                } label: {
                    Label("Wi-Fi Browser Transfer & URL Import...", systemImage: "wifi")
                }

                HStack {
                    Text("Managed Library & Saves")
                    Spacer()
                    Text(PixoraTheme.formatBytes(coordinator.totalStorageBytes))
                        .foregroundStyle(.secondary)
                }

                #if os(macOS)
                Button {
                    coordinator.openDataFolderInFinder()
                } label: {
                    Label("Open Pixora Data Folder in Finder", systemImage: "folder")
                }
                #else
                VStack(alignment: .leading, spacing: 4) {
                    Text("Files App Auto-Import Enabled")
                        .font(.subheadline.weight(.medium))
                    Text("Drop ROMs into Files App → On My iPhone → Pixora → Inbox and Pixora imports them automatically on open.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                #endif
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .sheet(isPresented: $showWiFiSheet) {
            WiFiImportSheet(wifiServer: coordinator.wifiServer)
        }
        .fileImporter(
            isPresented: $showCoreImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                coordinator.installExternalCore(from: url)
            }
        }
        .onAppear {
            coordinator.refreshCoresAndStorage()
        }
    }
}
