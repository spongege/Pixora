import SwiftUI
import PixoraCore
import PixoraEmulation

@main
struct PixoraApp: App {
    @StateObject private var coordinator = AppCoordinator()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootContentView()
                .environmentObject(coordinator)
                .environmentObject(coordinator.settings)
                .environmentObject(coordinator.session)
                .environmentObject(coordinator.controllerManager)
                .preferredColorScheme(.dark)
                .task {
                    await coordinator.bootstrap()
                }
                .onOpenURL { url in
                    Task { await coordinator.importURLs([url]) }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .background {
                        Task { await coordinator.session.handleAppBackgrounded() }
                    }
                }
        }
        #if os(macOS)
        .defaultSize(width: 1120, height: 740)
        .commands {
            PixoraMacCommands(coordinator: coordinator)
        }
        #endif
    }
}

struct RootContentView: View {
    @EnvironmentObject private var coordinator: AppCoordinator

    var body: some View {
        ZStack {
            #if os(macOS)
            if coordinator.isGameplayPresented {
                GameplayView()
                    .transition(.opacity)
            } else {
                MacLibraryView()
            }
            #else
            IOSRootTabView()
                .fullScreenCover(isPresented: $coordinator.isGameplayPresented) {
                    GameplayView()
                        .environmentObject(coordinator)
                        .environmentObject(coordinator.settings)
                        .environmentObject(coordinator.session)
                        .environmentObject(coordinator.controllerManager)
                }
            #endif
        }
        .alert(
            "Pixora",
            isPresented: Binding(
                get: { coordinator.errorMessage != nil },
                set: { if !$0 { coordinator.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { coordinator.errorMessage = nil }
        } message: {
            Text(coordinator.errorMessage ?? "")
        }
    }
}

#if os(macOS)
struct PixoraMacCommands: Commands {
    @ObservedObject var coordinator: AppCoordinator

    var body: some Commands {
        CommandMenu("Emulation") {
            Button(coordinator.session.state == .paused ? "Resume Game" : "Pause Game") {
                coordinator.session.togglePause()
            }
            .keyboardShortcut("p", modifiers: .command)
            .disabled(!coordinator.isGameplayPresented)

            Button("Reset Console") {
                coordinator.session.reset()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!coordinator.isGameplayPresented)

            Divider()

            Button("Quick Save") {
                Task { _ = try? await coordinator.session.quickSave() }
            }
            .keyboardShortcut("s", modifiers: .command)
            .disabled(!coordinator.isGameplayPresented)

            Button("Quick Load") {
                Task { try? await coordinator.session.quickLoad() }
            }
            .keyboardShortcut("l", modifiers: .command)
            .disabled(!coordinator.isGameplayPresented)

            Divider()

            Button(coordinator.session.isFastForwarding ? "Disable Fast-Forward" : "Fast-Forward") {
                coordinator.session.toggleFastForward()
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(!coordinator.isGameplayPresented)

            Menu("Video Filter") {
                ForEach(VideoFilter.allCases) { filter in
                    Button(filter.displayName) {
                        coordinator.settings.videoFilter = filter
                    }
                }
            }

            Divider()

            Button("Open Pixora Data Folder") {
                coordinator.openDataFolderInFinder()
            }
        }
    }
}
#endif
