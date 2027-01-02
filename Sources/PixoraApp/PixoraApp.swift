import SwiftUI
import CoreSpotlight
import PixoraCore
import PixoraEmulation
#if os(macOS)
import AppKit
#endif

@main
struct PixoraApp: App {
    @StateObject private var coordinator = AppCoordinator()
    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
    @NSApplicationDelegateAdaptor(PixoraApplicationDelegate.self) private var applicationDelegate
    #endif

    var body: some Scene {
        WindowGroup {
            RootContentView()
                .environmentObject(coordinator)
                .environmentObject(coordinator.settings)
                .environmentObject(coordinator.session)
                .environmentObject(coordinator.controllerManager)
                .environmentObject(coordinator.inputAggregator)
                .preferredColorScheme(.dark)
                #if os(macOS)
                .onAppear { applicationDelegate.coordinator = coordinator }
                #else
                .onAppear { ExternalDisplayHub.shared.attach(coordinator.session) }
                #endif
                .task {
                    await coordinator.bootstrap()
                }
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    guard let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                          let url = URL(string: id), GameLaunchLink.digest(from: url) != nil else { return }
                    Task { await coordinator.handleOpenURL(url) }
                }
                .onOpenURL { url in
                    Task { await coordinator.handleOpenURL(url) }
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .background {
                        Task { await coordinator.session.handleAppBackgrounded() }
                    } else if newPhase == .active {
                        Task { await coordinator.scanInboxSilently() }
                    }
                }
        }
        #if os(macOS)
        .defaultSize(width: 1140, height: 760)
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
                        .environmentObject(coordinator.inputAggregator)
                }
            #endif
        }
        .sheet(item: $coordinator.repairGame) { game in
            NavigationStack {
                Form {
                    GameRepairControls(game: game) {
                        coordinator.repairGame = nil
                        Task { await coordinator.resumeLatestSave(for: game) }
                    }
                }
                    .navigationTitle(game.title)
                    .toolbar { Button("Done") { coordinator.repairGame = nil } }
            }
            #if os(macOS)
            .frame(minWidth: 440, minHeight: 230)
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
@MainActor
final class PixoraApplicationDelegate: NSObject, NSApplicationDelegate {
    weak var coordinator: AppCoordinator?
    private var finishing = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let coordinator, coordinator.hasGameplayToFinish else { return .terminateNow }
        guard !finishing else { return .terminateLater }
        finishing = true
        Task {
            await coordinator.finishBeforeQuit()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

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

            Button("Capture Screenshot") {
                _ = coordinator.session.saveScreenshotToDisk()
            }
            .keyboardShortcut("3", modifiers: [.command, .shift])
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
