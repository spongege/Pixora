import SwiftUI
import PixoraCore
import PixoraEmulation
import PixoraRenderAudio
import PixoraInput

/// Unified game runner delivering a native desktop window on macOS and an authentic console handheld on iPhone,
/// with a translucent handheld Pause Grid Overlay, Save States, Cheats, Hold-Lock/Turbo, Shaders, and Screenshots.
struct GameplayView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var session: EmulationSession
    @EnvironmentObject private var controllerManager: GameControllerManager
    @EnvironmentObject private var inputAggregator: InputAggregator

    @State private var showPauseOverlay: Bool = false
    @State private var showSaveManager: Bool = false
    @State private var showCheats: Bool = false

    private var activeGame: GameEntry? { session.activeGame }

    var body: some View {
        ZStack {
            PixoraTheme.bezelDark.ignoresSafeArea()

            #if os(macOS)
            macGameplayLayout
            #else
            iosGameplayLayout
            #endif

            // Floating status toast (e.g. "Quick Saved", "Screenshot Saved", "Applied 2 Cheat(s)")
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

            // Translucent Handheld Console Pause Grid Overlay
            if showPauseOverlay {
                HandheldPauseOverlay(
                    game: activeGame,
                    onResume: {
                        showPauseOverlay = false
                        session.resume()
                    },
                    onOpenSaves: {
                        showPauseOverlay = false
                        showSaveManager = true
                    },
                    onOpenCheats: {
                        showPauseOverlay = false
                        showCheats = true
                    },
                    onScreenshot: {
                        _ = session.saveScreenshotToDisk()
                        coordinator.haptics.triggerActionConfirm()
                    },
                    onExit: {
                        showPauseOverlay = false
                        Task { await coordinator.exitGameplay() }
                    }
                )
                .transition(.opacity)
                .animation(.easeOut(duration: 0.16), value: showPauseOverlay)
            }
        }
        .onChange(of: coordinator.pauseMenuRequested) { _, requested in
            if requested {
                showPauseOverlay = true
                coordinator.pauseMenuRequested = false
            }
        }
        .sheet(isPresented: $showSaveManager, onDismiss: {
            if !showPauseOverlay && !showCheats && session.state == .paused {
                session.resume()
            }
        }) {
            if let game = activeGame {
                SaveManagerView(game: game, isInGame: true)
                    #if os(macOS)
                    .frame(minWidth: 580, minHeight: 480)
                    #endif
            }
        }
        .sheet(isPresented: $showCheats, onDismiss: {
            if !showPauseOverlay && !showSaveManager && session.state == .paused {
                session.resume()
            }
        }) {
            if let game = activeGame {
                CheatsView(game: game, isInGame: true)
            }
        }
    }

    // MARK: - macOS Desktop Layout

    #if os(macOS)
    private var macGameplayLayout: some View {
        let system = activeGame?.system ?? .nes
        let skin = settings.resolvedSkin(for: system, display: .desktop, installed: coordinator.customSkins)
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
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
                        if showPauseOverlay {
                            showPauseOverlay = false
                            session.resume()
                        } else {
                            session.togglePause()
                        }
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

                    if activeGame?.system.supportsCheats == true {
                        Button {
                            session.pause()
                            showCheats = true
                        } label: {
                            Image(systemName: "wand.and.stars")
                        }
                        .help("Cheat Codes")
                    }

                    Button {
                        _ = session.saveScreenshotToDisk()
                    } label: {
                        Image(systemName: "camera")
                    }
                    .help("Screenshot (⇧⌘3)")

                    Button {
                        session.toggleFastForward()
                    } label: {
                        Image(systemName: "forward.fill")
                            .foregroundStyle(session.isFastForwarding ? PixoraTheme.accentAmber : .primary)
                    }
                    .help("Fast-Forward (Space)")

                    if activeGame?.system == .nds {
                        Menu {
                            ForEach(DSScreenLayout.allCases) { layout in
                                Button {
                                    settings.dsScreenLayout = layout
                                } label: {
                                    if settings.dsScreenLayout == layout {
                                        Label(layout.displayName, systemImage: "checkmark")
                                    } else {
                                        Text(layout.displayName)
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "rectangle.split.1x2")
                        }
                        .help("DS Screen Layout")
                    }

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
                        showPauseOverlay = true
                    } label: {
                        Image(systemName: "square.grid.2x2")
                    }
                    .help("Console Menu (Esc)")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(PixoraTheme.surfaceElevated)

            ZStack {
                if !showPauseOverlay {
                    MacKeyCaptureView(mapping: coordinator.keyboardMapping) { action, pressed in
                        handleMacKey(action, pressed: pressed)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                MetalViewportView(
                    frameExchange: session.frameExchange,
                    videoFilter: session.effectiveVideoFilter,
                    aspectMode: session.effectiveAspectMode,
                    isPaused: session.state == .paused,
                    onPointerChanged: (activeGame?.system.supportsTouchScreen == true) ? { ptr in
                        session.setPointer(ptr)
                    } : nil
                )
                .padding(skin.theme == .minimalistGlass && skin.custom == nil ? 0 : 12)
                .background {
                    DesktopBezel(system: system, theme: skin.theme, custom: skin.custom,
                                 imageURL: skin.custom.flatMap { coordinator.skinManager.backgroundImageURL(for: $0) })
                }
            }
        }
    }

    private func handleMacKey(_ action: KeyboardAction, pressed: Bool) {
        switch action {
        case .button(let btn):
            inputAggregator.updateKeyboard(button: btn, pressed: pressed)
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
                if showPauseOverlay {
                    showPauseOverlay = false
                    session.resume()
                } else {
                    session.pause()
                    showPauseOverlay = true
                }
            }
        }
    }
    #endif

    // MARK: - iPhone Authentic Handheld Console Layout

    #if os(iOS)
    private var iosGameplayLayout: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let system = activeGame?.system ?? .nes
            let effectiveOpacity = controllerManager.hasHardwareController
                ? min(settings.virtualPadOpacity, 0.16)
                : settings.virtualPadOpacity

            let skin = settings.resolvedSkin(for: system, display: isLandscape ? .landscape : .portrait,
                                             installed: coordinator.customSkins)
            let customSkin = skin.custom
            let customBGURL = customSkin.flatMap { coordinator.skinManager.backgroundImageURL(for: $0) }

            if isLandscape {
                ZStack {
                    MetalViewportView(
                        frameExchange: session.frameExchange,
                        videoFilter: session.effectiveVideoFilter,
                        aspectMode: session.effectiveAspectMode,
                        isPaused: session.state == .paused,
                        slice: session.splitsDSDisplay ? .bottom : .full,
                        onPointerChanged: system.supportsTouchScreen ? { ptr in
                            session.setPointer(ptr)
                        } : nil
                    )
                    .ignoresSafeArea()

                    VirtualHandheldPad(
                        system: system,
                        skinTheme: skin.theme,
                        customSkin: customSkin,
                        customBackgroundImageURL: customBGURL,
                        isLandscapeOverlay: true,
                        opacity: effectiveOpacity,
                        scale: settings.virtualPadScale,
                        hapticsEnabled: settings.hapticsEnabled,
                        sustainedButtons: inputAggregator.sustainedButtons,
                        turboButtons: inputAggregator.turboButtons,
                        onStateChanged: { touchState in
                            inputAggregator.updateTouch(touchState)
                        },
                        onAnalogChanged: { analog in
                            inputAggregator.updateTouchAnalog(analog)
                        },
                        placements: settings.touchLayouts.resolved(system: system, game: activeGame?.sha256, landscape: isLandscape)
                    )
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(!system.supportsTouchScreen || !controllerManager.hasHardwareController)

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
                    VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(session.state == .running ? PixoraTheme.accentMint : PixoraTheme.accentAmber)
                                .frame(width: 6, height: 6)
                            Text("PIXORA")
                                .font(.system(size: 11, weight: .black, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.55))
                            if let game = activeGame {
                                Text(game.system.shortName)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(PixoraTheme.accent(for: game.system))
                            }
                            Spacer()
                            if settings.showPerformanceHUD { performanceHUD }
                        }
                        .padding(.horizontal, 14)

                        let screenAspect = (system == .nds) ? (session.splitsDSDisplay ? 4.0 / 3.0 : session.effectiveDSScreenLayout.aspectRatio) : system.displayAspectRatio
                        let maxScreenH: CGFloat = (system == .nds) ? geo.size.height * 0.56 : geo.size.height * 0.44

                        MetalViewportView(
                            frameExchange: session.frameExchange,
                            videoFilter: session.effectiveVideoFilter,
                            aspectMode: session.effectiveAspectMode,
                            isPaused: session.state == .paused,
                            slice: session.splitsDSDisplay ? .bottom : .full,
                            onPointerChanged: system.supportsTouchScreen ? { ptr in
                                session.setPointer(ptr)
                            } : nil
                        )
                        .aspectRatio(CGFloat(screenAspect), contentMode: .fit)
                        .frame(maxHeight: maxScreenH)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.white.opacity(0.14), lineWidth: 1.5)
                        )
                        .padding(.horizontal, 10)
                    }
                    .padding(.vertical, 10)
                    .background(Color.black)

                    // Quick Handheld Action Strip
                    HStack(spacing: 8) {
                        handheldMiniButton(icon: "square.grid.2x2.fill", label: "Menu") {
                            session.pause()
                            showPauseOverlay = true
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
                        if settings.rewindEnabled {
                            handheldMiniButton(
                                icon: "backward.fill",
                                label: "Rewind",
                                active: session.isRewinding
                            ) {
                                session.setRewinding(!session.isRewinding)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(PixoraTheme.surfaceElevated)

                    // Authentic Per-Console Multi-Touch Handheld Deck
                    VirtualHandheldPad(
                        system: system,
                        skinTheme: skin.theme,
                        customSkin: customSkin,
                        customBackgroundImageURL: customBGURL,
                        isLandscapeOverlay: false,
                        opacity: effectiveOpacity,
                        scale: settings.virtualPadScale,
                        hapticsEnabled: settings.hapticsEnabled,
                        sustainedButtons: inputAggregator.sustainedButtons,
                        turboButtons: inputAggregator.turboButtons,
                        onStateChanged: { touchState in
                            inputAggregator.updateTouch(touchState)
                        },
                        onAnalogChanged: { analog in
                            inputAggregator.updateTouchAnalog(analog)
                        },
                        placements: settings.touchLayouts.resolved(system: system, game: activeGame?.sha256, landscape: isLandscape)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .statusBarHidden(true)
    }

    private var quickActionPillBar: some View {
        HStack(spacing: 10) {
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
                showPauseOverlay = true
            } label: {
                Image(systemName: "square.grid.2x2.fill")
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
            Text(String(format: "%.1f Hz", session.telemetry.fps))
            Text(String(format: "%.1fms", session.telemetry.frameTimeMs))
            if session.isFastForwarding {
                Text(String(format: "%.0f emu FPS", session.telemetry.emulatedFPS))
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

// MARK: - Translucent Handheld Console Pause Grid Overlay

private struct HandheldPauseOverlay: View {
    let game: GameEntry?
    let onResume: () -> Void
    let onOpenSaves: () -> Void
    let onOpenCheats: () -> Void
    let onScreenshot: () -> Void
    let onExit: () -> Void

    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var session: EmulationSession
    @EnvironmentObject private var inputAggregator: InputAggregator

    @State private var editingLayout = false
    @State private var expandedPanel: ExpandedPanel? = nil
    @State private var recentStates: [SaveStateRecord] = []

    private enum ExpandedPanel {
        case display
        case holdTurbo
    }

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture { onResume() }

            ScrollView {
                VStack(spacing: 16) {
                    // Header
                    VStack(spacing: 4) {
                        Text(game?.title ?? "Paused")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let coreName = session.activeCoreName {
                            Text("\(game?.system.shortName ?? "") • \(coreName)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.top, 10)

                    // Live Save State Thumbnail Quick-Strip (1-tap resume or save new slot)
                    if let activeGame = game, !recentStates.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("RECENT SAVE STATES (TAP TO LOAD)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(recentStates.prefix(5)) { rec in
                                        Button {
                                            Task {
                                                try? await session.loadState(rec)
                                                onResume()
                                            }
                                        } label: {
                                            VStack(spacing: 4) {
                                                let thumbURL = coordinator.paths.saveStateDirectory(for: activeGame.id)
                                                    .appendingPathComponent(rec.thumbnailFileName ?? "")
                                                if rec.thumbnailFileName != nil, let data = try? Data(contentsOf: thumbURL) {
                                                    PlatformDataImage(data: data)
                                                        .scaledToFill()
                                                        .frame(width: 84, height: 56)
                                                        .clipped()
                                                        .clipShape(RoundedRectangle(cornerRadius: 7))
                                                } else {
                                                    RoundedRectangle(cornerRadius: 7)
                                                        .fill(Color.black.opacity(0.6))
                                                        .frame(width: 84, height: 56)
                                                        .overlay(Image(systemName: "camera").font(.caption).foregroundStyle(.secondary))
                                                }
                                                Text(rec.label)
                                                    .font(.system(size: 9, weight: .semibold))
                                                    .foregroundStyle(.white)
                                                    .lineLimit(1)
                                            }
                                            .frame(width: 88)
                                            .padding(4)
                                            .background(PixoraTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 10))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    // Action Tile Grid
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3),
                        spacing: 10
                    ) {
                        pauseTile("Resume", icon: "play.fill", tint: PixoraTheme.accentMint, filled: true) {
                            onResume()
                        }
                        pauseTile("Quick Save", icon: "square.and.arrow.down", tint: PixoraTheme.accentAmber) {
                            Task {
                                _ = try? await session.quickSave()
                                onResume()
                            }
                        }
                        pauseTile("Quick Load", icon: "arrow.counterclockwise", tint: PixoraTheme.accentAmber) {
                            Task {
                                try? await session.quickLoad()
                                onResume()
                            }
                        }
                        pauseTile("Save States", icon: "opticaldiscdrive.fill", tint: .white) {
                            onOpenSaves()
                        }
                        pauseTile(
                            session.isFastForwarding ? "Speed \(settings.fastForwardMultiplier)x" : "Fast-Forward",
                            icon: "forward.fill",
                            tint: session.isFastForwarding ? PixoraTheme.accentAmber : .white,
                            filled: session.isFastForwarding
                        ) {
                            session.toggleFastForward()
                        }
                        pauseTile("Cheats", icon: "wand.and.stars", tint: .white) {
                            onOpenCheats()
                        }
                        pauseTile(
                            "Hold / Turbo",
                            icon: "bolt.circle.fill",
                            tint: (!inputAggregator.sustainedButtons.isEmpty || !inputAggregator.turboButtons.isEmpty)
                                ? PixoraTheme.accentAmber : .white,
                            filled: expandedPanel == .holdTurbo
                        ) {
                            expandedPanel = (expandedPanel == .holdTurbo) ? nil : .holdTurbo
                        }
                        pauseTile(
                            "Display",
                            icon: "sparkles.tv.fill",
                            tint: .white,
                            filled: expandedPanel == .display
                        ) {
                            expandedPanel = (expandedPanel == .display) ? nil : .display
                        }
                        pauseTile("Screenshot", icon: "camera.fill", tint: .white) {
                            onScreenshot()
                        }
                    }

                    // Expandable Hold-Lock & Turbo Auto-Fire Subpanel
                    if expandedPanel == .holdTurbo {
                        holdTurboPanel
                    }

                    // Expandable Display & Audio Subpanel
                    if expandedPanel == .display {
                        displayAudioPanel
                    }

                    // Bottom Console Controls
                    if session.discs.count > 1 {
                        Picker("Disc", selection: Binding(get: { session.discs.index }, set: { session.selectDisc($0) })) {
                            ForEach(0..<session.discs.count, id: \.self) { index in
                                Text("Disc \(index + 1)").tag(index)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    HStack(spacing: 12) {
                        Button {
                            session.reset()
                            onResume()
                        } label: {
                            Label("Reset", systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(PixoraTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 12))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)

                        Button {
                            onExit()
                        } label: {
                            Label(settings.autoSaveOnExit ? "Save & Quit" : "Quit", systemImage: "rectangle.portrait.and.arrow.right")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Color.red.opacity(0.82), in: RoundedRectangle(cornerRadius: 12))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
                .frame(maxWidth: 440)
                .background(PixoraTheme.surfaceElevated.opacity(0.92), in: RoundedRectangle(cornerRadius: 22))
                .overlay(
                    RoundedRectangle(cornerRadius: 22)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
                .padding(20)
            }
            .task {
                if let g = game {
                    recentStates = await coordinator.saveManager.listSaveStates(for: g.id)
                }
            }
        }
    }

    private func pauseTile(
        _ title: String,
        icon: String,
        tint: Color,
        filled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.title3.weight(.semibold))
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(filled ? tint : PixoraTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(filled ? Color.black : tint)
        }
        .buttonStyle(.plain)
    }

    private var holdTurboPanel: some View {
        let buttons: [RetroButton] = [.a, .b, .x, .y, .l, .r]
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("HOLD-LOCK (SUSTAIN)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(PixoraTheme.accentAmber)
                Spacer()
                if !inputAggregator.sustainedButtons.isEmpty {
                    Button("Clear") { inputAggregator.clearSustained() }
                        .font(.caption2)
                }
            }
            HStack(spacing: 8) {
                ForEach(buttons, id: \.rawValue) { btn in
                    let on = inputAggregator.isSustained(btn)
                    Button(btn.displayLabel) {
                        inputAggregator.toggleSustained(btn)
                    }
                    .font(.caption.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(on ? PixoraTheme.accentAmber : PixoraTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(on ? Color.black : Color.white)
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Text("TURBO AUTO-FIRE (15Hz)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(PixoraTheme.accentMint)
                Spacer()
                if !inputAggregator.turboButtons.isEmpty {
                    Button("Clear") { inputAggregator.clearTurbo() }
                        .font(.caption2)
                }
            }
            HStack(spacing: 8) {
                ForEach(buttons, id: \.rawValue) { btn in
                    let on = inputAggregator.isTurbo(btn)
                    Button(btn.displayLabel) {
                        inputAggregator.toggleTurbo(btn)
                    }
                    .font(.caption.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(on ? PixoraTheme.accentMint : PixoraTheme.surfaceCard, in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(on ? Color.black : Color.white)
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 14))
    }

    private var displayAudioPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let game {
                SkinProfilePickers(system: game.system)
                #if os(iOS)
                Button("Edit Touch Layout…") { editingLayout = true }
                    .sheet(isPresented: $editingLayout) { TouchLayoutEditor(game: game) }
                #endif
            }
            Picker("Filter", selection: $settings.videoFilter) {
                ForEach(VideoFilter.allCases) { f in Text(f.displayName).tag(f) }
            }
            .pickerStyle(.segmented)

            Picker("Aspect", selection: $settings.aspectMode) {
                ForEach(AspectMode.allCases) { m in Text(m.displayName).tag(m) }
            }
            .pickerStyle(.segmented)

            if game?.system == .gb {
                Picker("DMG Palette", selection: $settings.dmgPalette) {
                    ForEach(DMGPalette.allCases) { p in Text(p.displayName).tag(p) }
                }
            }

            if game?.system == .nds {
                if session.splitsDSDisplay { Label("Top screen on external display", systemImage: "tv") }
                Picker("DS Layout", selection: $settings.dsScreenLayout) {
                    ForEach(DSScreenLayout.allCases) { l in Text(l.displayName).tag(l) }
                }
            }

            HStack {
                Button {
                    settings.isMuted.toggle()
                } label: {
                    Image(systemName: settings.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 28)
                }
                .buttonStyle(.plain)
                Slider(value: $settings.audioVolume, in: 0...1)
                    .tint(PixoraTheme.accentAmber)
            }

            Toggle("Performance HUD", isOn: $settings.showPerformanceHUD)
                .font(.caption)
        }
        .padding(12)
        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 14))
    }
}
