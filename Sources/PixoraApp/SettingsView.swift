import SwiftUI
import UniformTypeIdentifiers
import PixoraCore
import PixoraEmulation
import PixoraInput

/// Cross-platform settings view for Video, Audio, Saves, Controls, External Cores, and Storage.
struct SettingsView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var controllerManager: GameControllerManager

    @State private var showCoreImporter: Bool = false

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
            }

            Section("Emulation & Saves") {
                Picker("Fast-Forward Speed", selection: $settings.fastForwardMultiplier) {
                    Text("2x").tag(2)
                    Text("3x").tag(3)
                    Text("4x").tag(4)
                }
                Toggle("Auto-Save State on Exit / Background", isOn: $settings.autoSaveOnExit)
                Toggle("Auto-Load Latest State on Launch", isOn: $settings.autoLoadOnLaunch)
            }

            Section("Controllers & Input") {
                if controllerManager.connectedControllers.isEmpty {
                    Label("No Hardware Controller Connected", systemImage: "gamecontroller")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(controllerManager.connectedControllers) { ctrl in
                        HStack {
                            Image(systemName: "gamecontroller.fill")
                                .foregroundStyle(PixoraTheme.accentMint)
                            VStack(alignment: .leading) {
                                Text(ctrl.name)
                                Text("Player \(ctrl.playerIndex + 1) • \(ctrl.category)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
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
                #else
                DisclosureGroup("Keyboard Controls (Player 1)") {
                    ForEach(RetroButton.allCases, id: \.rawValue) { btn in
                        HStack {
                            Text(btn.displayLabel)
                            Spacer()
                            Text(KeyboardMapping.label(forKeyCode: coordinator.keyboardMapping.keyCode(for: btn)))
                                .font(.system(.caption, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(PixoraTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    HStack {
                        Text("Fast-Forward / Rewind")
                        Spacer()
                        Text("Space / Tab").font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Quick Save / Quick Load")
                        Spacer()
                        Text("F5 / F8 (or ⌘S / ⌘L)").font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    Button("Reset Keyboard Defaults") {
                        coordinator.resetKeyboardMapping()
                    }
                }
                #endif
            }

            Section("Emulation Cores") {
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
                                Text("Install external core: \(sys.externalCoreCandidates.first ?? "core") (.dylib)")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                        Spacer()
                        Text(installed.isEmpty ? "Optional" : "Ready")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background((installed.isEmpty ? Color.orange : PixoraTheme.accentMint).opacity(0.2), in: Capsule())
                            .foregroundStyle(installed.isEmpty ? Color.orange : PixoraTheme.accentMint)
                    }
                }

                Button {
                    showCoreImporter = true
                } label: {
                    Label("Install External Core (.dylib)...", systemImage: "cpu")
                }
            }

            Section("Storage & Files") {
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
                    Text("Files App Access Enabled")
                        .font(.subheadline.weight(.medium))
                    Text("Manage ROMs, Saves, BIOS, and Cores directly in the iOS Files app under On My iPhone → Pixora.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                #endif
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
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
