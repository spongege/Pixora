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

/// Central application coordinator connecting library persistence, saves, cheats, artwork, Wi-Fi transfer, emulation, audio, and input.
@MainActor
final class AppCoordinator: ObservableObject {
    let paths: PixoraPaths
    let settings: AppSettings
    let store: LibraryStore
    let saveManager: SaveManager
    let cheatStore: CheatStore
    let artworkService: ArtworkService
    let skinManager: SkinManager
    let syncManager: LibrarySyncManager
    let importer: ROMImporter
    let wifiServer: WiFiImportServer
    let coreRegistry: CoreRegistry
    private let searchIndex = LibrarySearchIndex()
    let controllerManager: GameControllerManager
    let inputAggregator: InputAggregator
    let haptics: HapticsEngine
    let audioEngine: AudioOutputEngine
    let session: EmulationSession

    @Published var games: [GameEntry] = []
    @Published var allCollections: [String] = []
    @Published var availableCores: [CoreDescriptor] = []
    @Published var customSkins: [CustomSkinDescriptor] = []
    @Published var keyboardMapping: KeyboardMapping
    @Published private var importsInProgress: [UUID: String] = [:]
    var isImporting: Bool { !importsInProgress.isEmpty }
    var importActivity: String? {
        if importsInProgress.count > 1 { return "Importing \(importsInProgress.count) selections…" }
        return importsInProgress.values.first
    }
    @Published var isFetchingArtwork: Bool = false
    @Published var isSyncing: Bool = false
    @Published var lastSyncReport: SyncReport?
    @Published var importBannerMessage: String? { willSet { lastImport = nil } }
    @Published private(set) var lastImport: ImportSummary?
    @Published private(set) var recentSaves: [(game: GameEntry, state: SaveStateRecord)] = []
    @Published var errorMessage: String?
    @Published var repairGame: GameEntry?
    @Published var isGameplayPresented: Bool = false
    @Published var pauseMenuRequested: Bool = false
    @Published var totalStorageBytes: Int64 = 0

    private var cancellables: Set<AnyCancellable> = []
    private var startup: Task<Void, Never>?
    private var changingGame = false
    private var scanningInbox = false

    init(paths: PixoraPaths = .defaultStorage()) {
        self.paths = paths
        let settings = AppSettings()
        let store = LibraryStore(paths: paths)
        let saveManager = SaveManager(paths: paths)
        let cheatStore = CheatStore(paths: paths)
        let artworkService = ArtworkService(store: store)
        let skinManager = SkinManager(paths: paths)
        let syncManager = LibrarySyncManager(paths: paths, saveManager: saveManager)
        let importer = ROMImporter(paths: paths, store: store)
        let wifiServer = WiFiImportServer(importer: importer)
        let registry = CoreRegistry(paths: paths)
        let controllerManager = GameControllerManager()
        let inputAggregator = InputAggregator()
        let haptics = HapticsEngine(isEnabled: settings.hapticsEnabled)
        let audioEngine = AudioOutputEngine()
        let session = EmulationSession(
            paths: paths,
            store: store,
            saveManager: saveManager,
            cheatStore: cheatStore,
            registry: registry,
            settings: settings
        )

        self.settings = settings
        self.store = store
        self.saveManager = saveManager
        self.cheatStore = cheatStore
        self.artworkService = artworkService
        self.skinManager = skinManager
        self.syncManager = syncManager
        self.importer = importer
        self.wifiServer = wifiServer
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

        inputAggregator.onAnalogStateChanged = { [weak session] analog, player in
            session?.setAnalog(analog, player: player)
        }

        controllerManager.onInputChanged = { [weak inputAggregator] state, player in
            inputAggregator?.updateHardware(state, player: player)
        }

        controllerManager.onAnalogChanged = { [weak inputAggregator] analog, player in
            inputAggregator?.updateHardwareAnalog(analog, player: player)
        }

        controllerManager.onShortcut = { [weak self] shortcut in
            guard let self, self.isGameplayPresented, self.session.state == .running else { return }
            switch shortcut {
            case .fastForward: self.session.toggleFastForward()
            case .quickSave:
                Task {
                    do { _ = try await self.session.quickSave() }
                    catch { self.errorMessage = error.localizedDescription }
                }
            }
        }
        controllerManager.onMenuTriggered = { [weak self] in
            guard let self, self.isGameplayPresented else { return }
            self.session.pause()
            self.pauseMenuRequested = true
        }

        wifiServer.onImportFinished = { [weak self] summary in
            Task { await self?.finishImport(summary) }
        }

        settings.$audioVolume
            .combineLatest(settings.$isMuted)
            .sink { [weak audioEngine] vol, muted in
                audioEngine?.updateVolume(vol, isMuted: muted)
            }
            .store(in: &cancellables)

        settings.$respectSilentSwitch
            .combineLatest(settings.$mixWithBackgroundAudio)
            .sink { [weak audioEngine] silent, mix in
                audioEngine?.configureAudioBehavior(respectSilentSwitch: silent, mixWithBackgroundAudio: mix)
            }
            .store(in: &cancellables)

        settings.$dmgPalette
            .sink { [weak session] palette in
                session?.applyDMGPalette(palette)
            }
            .store(in: &cancellables)

        settings.$dsScreenLayout
            .sink { [weak session] layout in
                session?.applyDSScreenLayout(layout)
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
        if let startup { await startup.value; return }
        let task = Task { await loadLibrary() }
        startup = task
        await task.value
    }

    private func loadLibrary() async {
        do {
            try paths.ensureDirectoriesExist()
            _ = try await store.load()
            await refreshLibrary()
            refreshCoresAndStorage()
            await scanInboxSilently()
            if settings.autoSyncOnLaunch && settings.syncFolderBookmark != nil {
                await runSyncNow()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func scanInboxSilently() async {
        guard !scanningInbox else { return }
        scanningInbox = true
        defer { scanningInbox = false }
        let summary = await importer.scanInbox()
        if summary.totalProcessed > 0 { await finishImport(summary) }
    }

    func refreshLibrary() async {
        games = await store.allGames(sortedBy: settings.librarySortOrder)
        searchIndex.update(games)
        allCollections = await store.allCollectionNames()
        recentSaves = await saveManager.recentCheckpoints(for: games, limit: 6)
    }

    func refreshCoresAndStorage() {
        availableCores = coreRegistry.allAvailableCores()
        customSkins = skinManager.listCustomSkins()
        totalStorageBytes = paths.totalStorageBytes()
    }

    func handleOpenURL(_ url: URL) async {
        await bootstrap()
        if url.isFileURL {
            let result = await importer.importURLs([url])
            await finishImport(result)
            if let game = result.singlePlayableGame { await launchGame(game) }
        } else if let digest = GameLaunchLink.digest(from: url) {
            if let game = await store.game(sha256: digest) {
                await resumeLatestSave(for: game)
            } else {
                errorMessage = "Import this game's ROM on this device to use its shortcut."
            }
        }
    }

    func importURLs(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        let id = UUID()
        importsInProgress[id] = "Scanning files…"
        defer { importsInProgress[id] = nil }
        let summary = await importer.importURLs(urls) { @MainActor name in
            self.importsInProgress[id] = "Importing \(name)…"
        }
        await finishImport(summary)
    }

    func importFromRemoteURLString(_ raw: String) async {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else {
            errorMessage = "Please enter a valid http:// or https:// ROM or ZIP URL."
            return
        }
        let id = UUID()
        importsInProgress[id] = "Downloading \(url.lastPathComponent)…"
        defer { importsInProgress[id] = nil }

        let summary = await importer.importFromRemoteURL(url)
        await finishImport(summary)
    }

    private func finishImport(_ summary: ImportSummary) async {
        await refreshLibrary()
        refreshCoresAndStorage()

        var parts: [String] = []
        if !summary.imported.isEmpty { parts.append("Imported \(summary.imported.count)") }
        if !summary.duplicates.isEmpty { parts.append("\(summary.duplicates.count) already in library") }
        if !summary.failed.isEmpty { parts.append("\(summary.failed.count) failed") }

        importBannerMessage = parts.isEmpty
            ? "No supported ROM files found."
            : parts.joined(separator: " • ")
        lastImport = summary

        if settings.autoFetchArtwork && !summary.imported.isEmpty {
            Task { await self.autoFetchArtwork(for: summary.imported) }
        }
    }

    func autoFetchArtwork(for targets: [GameEntry]) async {
        let count = await artworkService.fetchMissingArtwork(for: targets)
        if count > 0 {
            await refreshLibrary()
        }
    }

    func fetchArtwork(for game: GameEntry, force: Bool = true) async {
        isFetchingArtwork = true
        defer { isFetchingArtwork = false }
        let ok = await artworkService.fetchArtworkIfNeeded(for: game, force: force)
        await refreshLibrary()
        importBannerMessage = ok ? "Downloaded cover art for \(game.title)" : "No cover art match found for \(game.title)"
    }

    func fetchAllMissingArtwork() async {
        isFetchingArtwork = true
        defer { isFetchingArtwork = false }
        let count = await artworkService.fetchMissingArtwork(for: games)
        await refreshLibrary()
        importBannerMessage = count > 0 ? "Downloaded cover art for \(count) game(s)" : "All matching covers are already up to date"
    }

    func launchGame(_ game: GameEntry, resumeRecord: SaveStateRecord? = nil, batteryVersion: SaveVersion? = nil) async {
        guard !changingGame else { return }
        changingGame = true
        defer { changingGame = false }
        guard coreRegistry.hasAvailableCore(for: game.system) else {
            errorMessage = EmulationError.noCoreAvailable(game.system).localizedDescription
            return
        }
        let paths = self.paths
        let readiness = await Task.detached(priority: .userInitiated) { GameReadiness.check(game, paths: paths) }.value
        guard readiness == .ready else {
            repairGame = game
            return
        }
        let battery: Data?
        do {
            if let batteryVersion { battery = try await saveManager.batteryData(from: batteryVersion, for: game) }
            else { battery = nil }
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        do {
            audioEngine.stop()
            inputAggregator.resetAll()
            try await session.loadAndStart(game: game, resumeRecord: resumeRecord, restoredBattery: battery)
            audioEngine.configureAudioBehavior(
                respectSilentSwitch: settings.respectSilentSwitch,
                mixWithBackgroundAudio: settings.mixWithBackgroundAudio
            )
            audioEngine.updateVolume(settings.audioVolume, isMuted: settings.isMuted)
            audioEngine.start(ringBuffer: session.audioRingPointer, sampleRate: session.sampleRate)
            controllerManager.activate(game.system)
            isGameplayPresented = true
            pauseMenuRequested = false
        } catch {
            isGameplayPresented = false
            errorMessage = error.localizedDescription
        }
    }

    func resumeLatestSave(for game: GameEntry) async {
        let latest = await saveManager.latestSaveState(for: game.id)
        await launchGame(game, resumeRecord: latest)
    }

    func updateGameSettings(_ game: GameEntry, overrides: GameOverrides, collections: [String]) async {
        _ = try? await store.updateOverrides(id: game.id, overrides: overrides)
        _ = try? await store.setCollections(id: game.id, collections: collections)
        await refreshLibrary()
    }

    func setArtworkData(for game: GameEntry, data: Data) async {
        _ = try? await store.updateArtwork(id: game.id, imageData: data, fileExtension: "png")
        await refreshLibrary()
    }

    func batchSetFavorite(ids: Set<UUID>, isFavorite: Bool) async {
        try? await store.batchSetFavorite(ids: ids, isFavorite: isFavorite)
        await refreshLibrary()
    }

    func batchDelete(ids: Set<UUID>) async {
        try? await store.batchDelete(ids: ids, deleteFiles: true)
        await refreshLibrary()
        refreshCoresAndStorage()
    }

    func importCustomSkin(from url: URL) {
        do {
            let desc = try skinManager.importSkin(from: url)
            refreshCoresAndStorage()
            settings.activeCustomSkinID = desc.id
            importBannerMessage = "Imported skin: \(desc.name)"
        } catch {
            errorMessage = "Invalid skin package: \(error.localizedDescription)"
        }
    }

    func configureSyncFolder(_ folderURL: URL) {
        do {
            let bookmark = try LibrarySyncManager.makeBookmark(for: folderURL)
            settings.syncFolderBookmark = bookmark
            settings.syncFolderDisplayName = folderURL.lastPathComponent
            Task { await runSyncNow() }
        } catch {
            errorMessage = "Could not bind sync folder: \(error.localizedDescription)"
        }
    }

    func clearSyncFolder() {
        settings.syncFolderBookmark = nil
        settings.syncFolderDisplayName = nil
        lastSyncReport = nil
    }

    func runSyncNow() async {
        guard !isSyncing, let bm = settings.syncFolderBookmark,
              let url = LibrarySyncManager.resolveBookmark(bm) else {
            return
        }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let report = try await syncManager.sync(with: url, includeROMs: settings.syncIncludeROMs, games: games)
            lastSyncReport = report
            importBannerMessage = report.summaryText
            await refreshLibrary()
            refreshCoresAndStorage()
        } catch {
            errorMessage = "Sync failed: \(error.localizedDescription)"
        }
    }

    func createLocalBackup() async {
        do {
            let dest = try await syncManager.createLocalBackupSnapshot()
            refreshCoresAndStorage()
            importBannerMessage = "Backup saved: \(dest.lastPathComponent)"
        } catch {
            errorMessage = "Backup failed: \(error.localizedDescription)"
        }
    }

    func exitGameplay() async {
        guard !changingGame else { return }
        changingGame = true
        defer { changingGame = false }
        audioEngine.stop()
        inputAggregator.resetAll()
        controllerManager.activate(nil)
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
        saveKeyboardMapping(KeyboardMapping())
    }

    #if os(macOS)
    var hasGameplayToFinish: Bool { changingGame || session.state.isActive }

    func finishBeforeQuit() async {
        while changingGame { try? await Task.sleep(nanoseconds: 10_000_000) }
        if session.state.isActive { await exitGameplay() }
    }

    func openDataFolderInFinder() {
        try? paths.ensureDirectoriesExist()
        NSWorkspace.shared.open(paths.rootURL)
    }
    #endif
}
