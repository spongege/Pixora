import Foundation
import SwiftUI
import Combine
import PixoraCore
import PixoraEmulation
import PixoraRenderAudio
import PixoraInput

#if os(macOS)
import AppKit
#endif

/// Central application coordinator connecting library persistence, saves, emulation, audio, and input.
@MainActor
final class AppCoordinator: ObservableObject {
    let paths: PixoraPaths
    let settings: AppSettings
    let store: LibraryStore
    let saveManager: SaveManager
    let importer: ROMImporter
    let coreRegistry: CoreRegistry
    let controllerManager: GameControllerManager
    let inputAggregator: InputAggregator
    let haptics: HapticsEngine
    let audioEngine: AudioOutputEngine
    let session: EmulationSession

    @Published var games: [GameEntry] = []
    @Published var availableCores: [CoreDescriptor] = []
    @Published var keyboardMapping: KeyboardMapping
    @Published var isImporting: Bool = false
    @Published var importBannerMessage: String?
    @Published var errorMessage: String?
    @Published var isGameplayPresented: Bool = false
    @Published var pauseMenuRequested: Bool = false
    @Published var totalStorageBytes: Int64 = 0

    private var cancellables: Set<AnyCancellable> = []

    init(paths: PixoraPaths = .defaultStorage()) {
        self.paths = paths
        let settings = AppSettings()
        let store = LibraryStore(paths: paths)
        let saveManager = SaveManager(paths: paths)
        let importer = ROMImporter(paths: paths, store: store)
        let registry = CoreRegistry(paths: paths)
        let controllerManager = GameControllerManager()
        let inputAggregator = InputAggregator()
        let haptics = HapticsEngine(isEnabled: settings.hapticsEnabled)
        let audioEngine = AudioOutputEngine()
        let session = EmulationSession(
            paths: paths,
            store: store,
            saveManager: saveManager,
            registry: registry,
            settings: settings
        )

        self.settings = settings
        self.store = store
        self.saveManager = saveManager
        self.importer = importer
        self.coreRegistry = registry
        self.controllerManager = controllerManager
        self.inputAggregator = inputAggregator
        self.haptics = haptics
        self.audioEngine = audioEngine
        self.session = session
        self.keyboardMapping = KeyboardMapping.load()

        wireBindings()
    }

    private func wireBindings() {
        inputAggregator.onCombinedStateChanged = { [weak session] state, player in
            session?.setInput(state, player: player)
        }

        controllerManager.onInputChanged = { [weak inputAggregator] state, player in
            inputAggregator?.updateHardware(state, player: player)
        }

        controllerManager.onMenuTriggered = { [weak self] in
            guard let self, self.isGameplayPresented else { return }
            self.session.pause()
            self.pauseMenuRequested = true
        }

        settings.$audioVolume
            .combineLatest(settings.$isMuted)
            .sink { [weak audioEngine] vol, muted in
                audioEngine?.updateVolume(vol, isMuted: muted)
            }
            .store(in: &cancellables)

        settings.$hapticsEnabled
            .sink { [weak haptics] enabled in
                haptics?.isEnabled = enabled
            }
            .store(in: &cancellables)

        settings.$librarySortOrder
            .sink { [weak self] _ in
                Task { await self?.refreshLibrary() }
            }
            .store(in: &cancellables)

        session.$state
            .sink { [weak audioEngine] st in
                switch st {
                case .running: audioEngine?.setPaused(false)
                case .paused:  audioEngine?.setPaused(true)
                default: break
                }
            }
            .store(in: &cancellables)
    }

    func bootstrap() async {
        do {
            try paths.ensureDirectoriesExist()
            _ = try await store.load()
            await refreshLibrary()
            refreshCoresAndStorage()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshLibrary() async {
        games = await store.allGames(sortedBy: settings.librarySortOrder)
    }

    func refreshCoresAndStorage() {
        availableCores = coreRegistry.allAvailableCores()
        totalStorageBytes = paths.totalStorageBytes()
    }

    func importURLs(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        isImporting = true
        defer { isImporting = false }

        let summary = await importer.importURLs(urls)
        await refreshLibrary()
        refreshCoresAndStorage()

        var parts: [String] = []
        if !summary.imported.isEmpty { parts.append("Imported \(summary.imported.count)") }
        if !summary.duplicates.isEmpty { parts.append("\(summary.duplicates.count) already in library") }
        if !summary.failed.isEmpty { parts.append("\(summary.failed.count) failed") }

        if parts.isEmpty {
            importBannerMessage = "No supported ROM files found."
        } else {
            importBannerMessage = parts.joined(separator: " • ")
        }
    }

    func launchGame(_ game: GameEntry, resumeRecord: SaveStateRecord? = nil) async {
        guard coreRegistry.hasAvailableCore(for: game.system) else {
            errorMessage = EmulationError.noCoreAvailable(game.system).localizedDescription
            return
        }
        do {
            inputAggregator.resetAll()
            try await session.loadAndStart(game: game, resumeRecord: resumeRecord)
            audioEngine.updateVolume(settings.audioVolume, isMuted: settings.isMuted)
            audioEngine.start(ringBuffer: session.audioRingPointer, sampleRate: session.sampleRate)
            isGameplayPresented = true
            pauseMenuRequested = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func exitGameplay() async {
        audioEngine.stop()
        inputAggregator.resetAll()
        await session.stop(autoSave: settings.autoSaveOnExit)
        isGameplayPresented = false
        pauseMenuRequested = false
        await refreshLibrary()
        refreshCoresAndStorage()
    }

    func toggleFavorite(_ game: GameEntry) async {
        _ = try? await store.toggleFavorite(id: game.id)
        await refreshLibrary()
    }

    func renameGame(_ game: GameEntry, newTitle: String) async {
        _ = try? await store.updateTitle(id: game.id, title: newTitle)
        await refreshLibrary()
    }

    func setArtwork(for game: GameEntry, imageURL: URL) async {
        let scoped = imageURL.startAccessingSecurityScopedResource()
        defer { if scoped { imageURL.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: imageURL) else { return }
        let ext = imageURL.pathExtension.isEmpty ? "png" : imageURL.pathExtension
        _ = try? await store.updateArtwork(id: game.id, imageData: data, fileExtension: ext)
        await refreshLibrary()
    }

    func deleteGame(_ game: GameEntry) async {
        do {
            try await store.delete(id: game.id, deleteFiles: true)
            await refreshLibrary()
            refreshCoresAndStorage()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func installExternalCore(from url: URL) {
        do {
            let dest = try coreRegistry.installExternalCore(from: url)
            refreshCoresAndStorage()
            importBannerMessage = "Installed core: \(dest.lastPathComponent)"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveKeyboardMapping(_ mapping: KeyboardMapping) {
        keyboardMapping = mapping
        mapping.save()
    }

    func resetKeyboardMapping() {
        let fresh = KeyboardMapping()
        saveKeyboardMapping(fresh)
    }

    #if os(macOS)
    func openDataFolderInFinder() {
        try? paths.ensureDirectoriesExist()
        NSWorkspace.shared.open(paths.rootURL)
    }
    #endif
}
