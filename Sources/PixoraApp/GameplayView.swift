import SwiftUI
import PixoraCore
import PixoraEmulation
import PixoraRenderAudio
import PixoraInput

/// Unified game runner screen delivering a native desktop window on macOS and an authentic handheld console on iPhone.
struct GameplayView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var session: EmulationSession
    @EnvironmentObject private var controllerManager: GameControllerManager

    @State private var showPauseMenu: Bool = false
    @State private var showSaveManager: Bool = false

    private var activeGame: GameEntry? { session.activeGame }

    var body: some View {
        ZStack {
            PixoraTheme.bezelDark.ignoresSafeArea()

            #if os(macOS)
            macGameplayLayout
            #else
            iosGameplayLayout
            #endif

            // Floating status toast (e.g. "Quick Saved", "Loaded Slot 1")
            if let toast = session.statusToast {
                VStack {
                    Text(toast)
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                        .padding(.top, 56)
                    Spacer()
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
                .animation(.easeOut(duration: 0.2), value: session.statusToast)
            }
        }
        .onChange(of: coordinator.pauseMenuRequested) { _, requested in
            if requested {
                showPauseMenu = true
                coordinator.pauseMenuRequested = false
            }
        }
        .sheet(isPresented: $showPauseMenu, onDismiss: {
            if !showSaveManager && session.state == .paused {
                session.resume()
            }
        }) {
            PauseMenuSheet(
                onResume: {
                    showPauseMenu = false
                    session.resume()
                },
                onOpenSaves: {
                    showPauseMenu = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        showSaveManager = true
                    }
                },
                onExit: {
                    showPauseMenu = false
                    Task { await coordinator.exitGameplay() }
                }
            )
        }
        .sheet(isPresented: $showSaveManager, onDismiss: {
            if session.state == .paused {
                session.resume()
            }
        }) {
            if let game = activeGame {
                SaveManagerView(game: game, isInGame: true)
                    #if os(macOS)
                    .frame(minWidth: 560, minHeight: 460)
                    #endif
            }
        }
    }

    // MARK: - macOS Desktop Layout

    #if os(macOS)
    private var macGameplayLayout: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    Task { await coordinator.exitGameplay() }
                } label: {
                    Label("Library", systemImage: "chevron.left")
                }

                if let game = activeGame {
                    Text(game.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(game.system.shortName)
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(PixoraTheme.accent(for: game.system).opacity(0.25), in: Capsule())
                        .foregroundStyle(PixoraTheme.accent(for: game.system))
                }

                Spacer()

                if settings.showPerformanceHUD {
                    performanceHUD
                }

                HStack(spacing: 6) {
                    Button {
                        session.togglePause()
                    } label: {
                        Image(systemName: session.state == .paused ? "play.fill" : "pause.fill")
                    }
                    .help("Pause / Resume (⌘P)")

                    Button {
                        Task { _ = try? await session.quickSave() }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .help("Quick Save (⌘S / F5)")

                    Button {
                        Task { try? await session.quickLoad() }
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .help("Quick Load (⌘L / F8)")

                    Button {
                        session.pause()
                        showSaveManager = true
                    } label: {
                        Label("Saves", systemImage: "opticaldiscdrive")
                    }

                    Button {
                        session.toggleFastForward()
                    } label: {
                        Image(systemName: "forward.fill")
                            .foregroundStyle(session.isFastForwarding ? PixoraTheme.accentAmber : .primary)
                    }
                    .help("Fast-Forward (Space)")

                    Menu {
                        ForEach(VideoFilter.allCases) { f in
                            Button {
                                settings.videoFilter = f
                            } label: {
                                if settings.videoFilter == f {
                                    Label(f.displayName, systemImage: "checkmark")
                                } else {
                                    Text(f.displayName)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "sparkles.tv")
                    }
                    .help("Video Filter")

                    Button {
                        settings.isMuted.toggle()
                    } label: {
                        Image(systemName: settings.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    }

                    Button {
                        session.pause()
                        showPauseMenu = true
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(PixoraTheme.surfaceElevated)

            ZStack {
                MetalViewportView(
                    frameExchange: session.frameExchange,
                    videoFilter: settings.videoFilter,
                    aspectMode: settings.aspectMode,
                    isPaused: session.state == .paused
                )

                MacKeyCaptureView(mapping: coordinator.keyboardMapping) { action, pressed in
                    handleMacKey(action, pressed: pressed)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func handleMacKey(_ action: KeyboardAction, pressed: Bool) {
        switch action {
        case .button(let btn):
            coordinator.inputAggregator.updateKeyboard(button: btn, pressed: pressed)
        case .fastForward:
            session.setFastForward(pressed)
        case .rewind:
            session.setRewinding(pressed)
        case .quickSave:
            if pressed { Task { _ = try? await session.quickSave() } }
        case .quickLoad:
            if pressed { Task { try? await session.quickLoad() } }
        case .pauseMenu:
            if pressed {
                session.pause()
                showPauseMenu = true
            }
        }
    }
    #endif

    // MARK: - iPhone Handheld Console Layout

    #if os(iOS)
    private var iosGameplayLayout: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let system = activeGame?.system ?? .nes
            let effectiveOpacity = controllerManager.hasHardwareController
                ? min(settings.virtualPadOpacity, 0.18)
                : settings.virtualPadOpacity

            if isLandscape {
                ZStack {
                    MetalViewportView(
                        frameExchange: session.frameExchange,
                        videoFilter: settings.videoFilter,
                        aspectMode: settings.aspectMode,
                        isPaused: session.state == .paused
                    )
                    .ignoresSafeArea()

                    VirtualHandheldPad(
                        profile: system.controlProfile,
                        isLandscapeOverlay: true,
                        opacity: effectiveOpacity,
                        hapticsEnabled: settings.hapticsEnabled,
                        accentColor: PixoraTheme.accent(for: system)
                    ) { touchState in
                        coordinator.inputAggregator.updateTouch(touchState)
                    }
                    .ignoresSafeArea(edges: .bottom)

                    VStack {
                        HStack {
                            if settings.showPerformanceHUD { performanceHUD }
                            Spacer()
                            quickActionPillBar
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        Spacer()
                    }
                }
            } else {
                // Portrait Authentic Handheld Console Deck
                VStack(spacing: 0) {
                    // Screen Bezel
                    VStack(spacing: 6) {
                        HStack {
                            Text("PIXORA")
                                .font(.system(size: 11, weight: .black, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.45))
                            if let game = activeGame {
                                Text(game.system.shortName)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(PixoraTheme.accent(for: game.system))
                            }
                            Spacer()
                            if settings.showPerformanceHUD { performanceHUD }
                        }
                        .padding(.horizontal, 14)

                        MetalViewportView(
                            frameExchange: session.frameExchange,
                            videoFilter: settings.videoFilter,
                            aspectMode: settings.aspectMode,
                            isPaused: session.state == .paused
                        )
                        .aspectRatio(CGFloat(system.displayAspectRatio), contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.white.opacity(0.12), lineWidth: 1.5)
                        )
                        .padding(.horizontal, 10)
                    }
                    .padding(.vertical, 10)
                    .background(Color.black)

                    // Quick Handheld Action Bar
                    HStack(spacing: 10) {
                        handheldMiniButton(icon: "line.3.horizontal", label: "Menu") {
                            session.pause()
                            showPauseMenu = true
                        }
                        handheldMiniButton(icon: "square.and.arrow.down", label: "Save") {
                            coordinator.haptics.triggerActionConfirm()
                            Task { _ = try? await session.quickSave() }
                        }
                        handheldMiniButton(icon: "arrow.counterclockwise", label: "Load") {
                            coordinator.haptics.triggerActionConfirm()
                            Task { try? await session.quickLoad() }
                        }
                        handheldMiniButton(
                            icon: "forward.fill",
                            label: "\(settings.fastForwardMultiplier)x",
                            active: session.isFastForwarding
                        ) {
                            session.toggleFastForward()
                        }
                        handheldMiniButton(
                            icon: "backward.fill",
                            label: "Rewind",
                            active: session.isRewinding
                        ) {
                            session.setRewinding(!session.isRewinding)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(PixoraTheme.surfaceElevated)

                    // Multi-Touch Handheld Controls Deck
                    VirtualHandheldPad(
                        profile: system.controlProfile,
                        isLandscapeOverlay: false,
                        opacity: effectiveOpacity,
                        hapticsEnabled: settings.hapticsEnabled,
                        accentColor: PixoraTheme.accent(for: system)
                    ) { touchState in
                        coordinator.inputAggregator.updateTouch(touchState)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(PixoraTheme.canvasBackground)
                }
            }
        }
        .statusBarHidden(true)
    }

    private var quickActionPillBar: some View {
        HStack(spacing: 8) {
            Button {
                session.toggleFastForward()
            } label: {
                Image(systemName: "forward.fill")
                    .foregroundStyle(session.isFastForwarding ? PixoraTheme.accentAmber : .white)
            }
            Button {
                Task { _ = try? await session.quickSave() }
            } label: {
                Image(systemName: "square.and.arrow.down")
            }
            Button {
                session.pause()
                showPauseMenu = true
            } label: {
                Image(systemName: "pause.circle.fill")
            }
        }
        .font(.subheadline)
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private func handheldMiniButton(icon: String, label: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.caption.weight(.bold))
                Text(label)
                    .font(.system(size: 9, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(active ? PixoraTheme.accentAmber : PixoraTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(active ? Color.black : Color.white)
        }
        .buttonStyle(.plain)
    }
    #endif

    private var performanceHUD: some View {
        HStack(spacing: 8) {
            Text(String(format: "%.1f FPS", session.telemetry.fps))
            Text(String(format: "%.1fms", session.telemetry.frameTimeMs))
            if session.isFastForwarding {
                Text("\(settings.fastForwardMultiplier)x")
                    .foregroundStyle(PixoraTheme.accentAmber)
            }
            if controllerManager.hasHardwareController {
                Image(systemName: "gamecontroller.fill")
                    .foregroundStyle(PixoraTheme.accentMint)
            }
        }
        .font(.system(size: 10, weight: .bold, design: .monospaced))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.65), in: Capsule())
        .foregroundStyle(.white)
    }
}

// MARK: - In-Game Pause Menu Sheet

private struct PauseMenuSheet: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var session: EmulationSession

    let onResume: () -> Void
    let onOpenSaves: () -> Void
    let onExit: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Session") {
                    Button { onResume() } label: {
                        Label("Resume Game", systemImage: "play.fill")
                            .foregroundStyle(PixoraTheme.accentMint)
                    }
                    Button {
                        Task {
                            _ = try? await session.quickSave()
                            onResume()
                        }
                    } label: {
                        Label("Quick Save", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        Task {
                            try? await session.quickLoad()
                            onResume()
                        }
                    } label: {
                        Label("Quick Load", systemImage: "arrow.counterclockwise")
                    }
                    Button { onOpenSaves() } label: {
                        Label("Save States & Battery RAM...", systemImage: "opticaldiscdrive")
                    }
                }

                Section("Display & Audio") {
                    Picker("Video Filter", selection: $settings.videoFilter) {
                        ForEach(VideoFilter.allCases) { f in
                            Text(f.displayName).tag(f)
                        }
                    }
                    Picker("Aspect Ratio", selection: $settings.aspectMode) {
                        ForEach(AspectMode.allCases) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    Toggle("Mute Audio", isOn: $settings.isMuted)
                    HStack {
                        Text("Volume")
                        Slider(value: $settings.audioVolume, in: 0...1)
                    }
                    Toggle("Performance HUD", isOn: $settings.showPerformanceHUD)
                }

                Section("Console") {
                    Button {
                        session.reset()
                        onResume()
                    } label: {
                        Label("Reset Console", systemImage: "arrow.clockwise")
                    }

                    Button(role: .destructive) {
                        onExit()
                    } label: {
                        Label(
                            settings.autoSaveOnExit ? "Auto-Save & Return to Library" : "Exit to Library",
                            systemImage: "rectangle.portrait.and.arrow.right"
                        )
                    }
                }
            }
            .navigationTitle(session.activeGame?.title ?? "Paused")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 460)
        #endif
    }
}
