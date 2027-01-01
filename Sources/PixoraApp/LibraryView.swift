import SwiftUI
import UniformTypeIdentifiers
import PixoraCore
import PixoraEmulation

// MARK: - Shared Library Helpers

private enum SidebarSection: Hashable {
    case allGames
    case recentlyPlayed
    case favorites
    case collection(String)
    case system(ConsoleSystem)
    case settings
}

private var romImportContentTypes: [UTType] {
    #if os(macOS)
    return [.item, .folder]
    #else
    return [.item]
    #endif
}

// MARK: - macOS Library (NavigationSplitView + Drag & Drop)

#if os(macOS)
struct MacLibraryView: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var settings: AppSettings

    @State private var selection: SidebarSection? = .allGames
    @State private var searchText: String = ""
    @State private var showImporter: Bool = false
    @State private var showWiFiImport: Bool = false
    @State private var isDropTargeted: Bool = false
    @State private var activeSavesGame: GameEntry?
    @State private var activeCheatsGame: GameEntry?
    @State private var activeSettingsGame: GameEntry?
    @State private var activeInfoGame: GameEntry?
    @State private var renamingGame: GameEntry?
    @State private var renameDraft: String = ""
    @State private var artworkTargetGame: GameEntry?
    @State private var isSelecting: Bool = false
    @State private var selectedIDs: Set<UUID> = []

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Library") {
                    Label("All Games", systemImage: "square.grid.2x2.fill")
                        .badge(coordinator.games.count)
                        .tag(SidebarSection.allGames)
                    Label("Recently Played", systemImage: "clock.fill")
                        .tag(SidebarSection.recentlyPlayed)
                    Label("Favorites", systemImage: "star.fill")
                        .badge(coordinator.games.filter(\.isFavorite).count)
                        .tag(SidebarSection.favorites)
                }

                if !coordinator.allCollections.isEmpty {
                    Section("Collections") {
                        ForEach(coordinator.allCollections, id: \.self) { col in
                            Label(col, systemImage: "folder.fill")
                                .badge(coordinator.games.filter { $0.collections?.contains(col) == true }.count)
                                .tag(SidebarSection.collection(col))
                        }
                    }
                }

                Section("Systems") {
                    ForEach(ConsoleSystem.allCases) { sys in
                        let count = coordinator.games.filter { $0.system == sys }.count
                        let ready = coordinator.availableCores.contains { $0.supportedSystems.contains(sys) }
                        HStack {
                            Circle()
                                .fill(PixoraTheme.accent(for: sys))
                                .frame(width: 8, height: 8)
                            Text(sys.shortName)
                            Spacer()
                            if !ready {
                                Text("Core")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            if count > 0 {
                                Text("\(count)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .tag(SidebarSection.system(sys))
                    }
                }

                Section("Console") {
                    Label("Settings & Cores", systemImage: "slider.horizontal.3")
                        .tag(SidebarSection.settings)
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Pixora")
        } detail: {
            if selection == .settings {
                NavigationStack {
                    SettingsView()
                }
            } else {
                libraryGridBody
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: romImportContentTypes,
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                Task { await coordinator.importURLs(urls) }
            }
        }
        .sheet(item: $artworkTargetGame) { game in
            ArtworkPickerSheet(game: game)
        }
        .sheet(item: $activeSettingsGame) { game in
            GameSettingsSheet(game: game)
        }
        .sheet(item: $activeSavesGame) { game in
            SaveManagerView(game: game, isInGame: false)
                .frame(minWidth: 560, minHeight: 460)
        }
        .sheet(item: $activeCheatsGame) { game in
            CheatsView(game: game, isInGame: false)
        }
        .sheet(item: $activeInfoGame) { game in
            GameInfoSheet(game: game)
        }
        .sheet(isPresented: $showWiFiImport) {
            WiFiImportSheet(wifiServer: coordinator.wifiServer)
        }
        .alert("Rename Game", isPresented: Binding(
            get: { renamingGame != nil },
            set: { if !$0 { renamingGame = nil } }
        )) {
            TextField("Title", text: $renameDraft)
            Button("Save") {
                if let game = renamingGame {
                    Task { await coordinator.renameGame(game, newTitle: renameDraft) }
                }
                renamingGame = nil
            }
            Button("Cancel", role: .cancel) { renamingGame = nil }
        }
    }

    private var filteredGames: [GameEntry] {
        var list = coordinator.games
        switch selection ?? .allGames {
        case .allGames:
            break
        case .recentlyPlayed:
            list = list.filter { $0.lastPlayedAt != nil }
                .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
        case .favorites:
            list = list.filter(\.isFavorite)
        case .collection(let col):
            list = list.filter { $0.collections?.contains(col) == true }
        case .system(let sys):
            list = list.filter { $0.system == sys }
        case .settings:
            list = []
        }
        if !searchText.isEmpty {
            list = list.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
        }
        return list
    }

    private var detailTitle: String {
        switch selection ?? .allGames {
        case .allGames: return "All Games"
        case .recentlyPlayed: return "Recently Played"
        case .favorites: return "Favorites"
        case .collection(let col): return col
        case .system(let sys): return sys.displayName
        case .settings: return "Settings"
        }
    }

    private var libraryGridBody: some View {
        ZStack {
            PixoraTheme.canvasBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                if let activity = coordinator.importActivity {
                    ProgressView(activity).controlSize(.small).padding(8)
                }
                if let banner = coordinator.importBannerMessage {
                    ImportResultView(message: banner)
                }

                if filteredGames.isEmpty {
                    EmptyLibraryView(
                        isFiltered: !searchText.isEmpty || (selection != .allGames),
                        onImportTap: { showImporter = true },
                        onWiFiTap: { showWiFiImport = true }
                    )
                } else {
                    ScrollView {
                        if selection == .allGames, searchText.isEmpty, !isSelecting, !coordinator.recentSaves.isEmpty {
                            RecentSavesView().padding([.top, .horizontal], 22)
                        }
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 165, maximum: 210), spacing: 18)],
                            spacing: 20
                        ) {
                            ForEach(filteredGames) { game in
                                GameCardView(
                                    game: game,
                                    artworkURL: coordinator.paths.artworkURL(for: game),
                                    hasCore: coordinator.availableCores.contains { $0.supportedSystems.contains(game.system) },
                                    isSelectionMode: isSelecting,
                                    isSelected: selectedIDs.contains(game.id),
                                    onPlay: {
                                        if isSelecting {
                                            toggleSelection(game.id)
                                        } else {
                                            Task { await coordinator.launchGame(game) }
                                        }
                                    },
                                    onResumeLatest: { Task { await coordinator.resumeLatestSave(for: game) } },
                                    onManageSaves: { activeSavesGame = game },
                                    onManageCheats: { activeCheatsGame = game },
                                    onGameSettings: { activeSettingsGame = game },
                                    onShowInfo: { activeInfoGame = game },
                                    onToggleFavorite: { Task { await coordinator.toggleFavorite(game) } },
                                    onRename: {
                                        renameDraft = game.title
                                        renamingGame = game
                                    },
                                    onChangeArtwork: { artworkTargetGame = game },
                                    onDelete: { Task { await coordinator.deleteGame(game) } }
                                )
                            }
                        }
                        .padding(22)
                    }
                }
            }

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(PixoraTheme.accentAmber, style: StrokeStyle(lineWidth: 3, dash: [10]))
                    .background(PixoraTheme.accentAmber.opacity(0.08))
                    .overlay(
                        VStack(spacing: 8) {
                            Image(systemName: "tray.and.arrow.down.fill")
                                .font(.system(size: 38))
                            Text("Drop ROMs, Folders, or ZIP Archives to Import")
                                .font(.headline)
                        }
                        .foregroundStyle(PixoraTheme.accentAmber)
                    )
                    .padding(16)
            }
        }
        .navigationTitle(detailTitle)
        .searchable(text: $searchText, prompt: "Search games...")
        .toolbar {
            ToolbarItemGroup {
                if isSelecting {
                    Text("\(selectedIDs.count) Selected")
                        .font(.caption.weight(.semibold))
                    Button {
                        Task {
                            await coordinator.batchSetFavorite(ids: selectedIDs, isFavorite: true)
                            isSelecting = false
                            selectedIDs.removeAll()
                        }
                    } label: {
                        Label("Favorite", systemImage: "star.fill")
                    }
                    .disabled(selectedIDs.isEmpty)

                    Button(role: .destructive) {
                        Task {
                            await coordinator.batchDelete(ids: selectedIDs)
                            isSelecting = false
                            selectedIDs.removeAll()
                        }
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .disabled(selectedIDs.isEmpty)

                    Button("Done") {
                        isSelecting = false
                        selectedIDs.removeAll()
                    }
                } else {
                    Menu {
                        Picker("Sort By", selection: $settings.librarySortOrder) {
                            ForEach(LibrarySortOrder.allCases) { order in
                                Text(order.displayName).tag(order)
                            }
                        }
                        Divider()
                        Button {
                            isSelecting = true
                            selectedIDs.removeAll()
                        } label: {
                            Label("Select Multiple Games", systemImage: "checkmark.circle")
                        }
                        Button {
                            Task { await coordinator.fetchAllMissingArtwork() }
                        } label: {
                            Label("Fetch Missing Box Art", systemImage: "photo.on.rectangle.angled")
                        }
                    } label: {
                        Label("Sort", systemImage: "arrow.up.arrow.down")
                    }

                    Button {
                        showWiFiImport = true
                    } label: {
                        Label("Wi-Fi / URL", systemImage: "wifi")
                    }

                    Button {
                        showImporter = true
                    } label: {
                        Label("Import ROMs", systemImage: "plus.circle.fill")
                    }
                }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleFileDrop(providers)
        }
    }

    private func toggleSelection(_ id: UUID) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) }
        else { selectedIDs.insert(id) }
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        var collected: [URL] = []
        let group = DispatchGroup()
        let lock = NSLock()

        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    lock.lock()
                    collected.append(url)
                    lock.unlock()
                } else if let url = item as? URL {
                    lock.lock()
                    collected.append(url)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            guard !collected.isEmpty else { return }
            Task { await coordinator.importURLs(collected) }
        }
        return true
    }
}
#endif

// MARK: - iPhone Root TabView

#if os(iOS)
struct IOSRootTabView: View {
    @EnvironmentObject private var coordinator: AppCoordinator

    var body: some View {
        TabView {
            IOSLibraryTab()
                .tabItem {
                    Label("Library", systemImage: "gamecontroller.fill")
                }

            IOSSavesOverviewTab()
                .tabItem {
                    Label("Saves", systemImage: "opticaldiscdrive.fill")
                }

            NavigationStack {
                SettingsView()
            }
            .tabItem {
                Label("Settings", systemImage: "slider.horizontal.3")
            }
        }
        .tint(PixoraTheme.accentAmber)
    }
}

private struct IOSLibraryTab: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @EnvironmentObject private var settings: AppSettings

    @State private var selectFolder = false
    @State private var selectedSystem: ConsoleSystem? = nil
    @State private var selectedCollection: String? = nil
    @State private var favoritesOnly: Bool = false
    @State private var searchText: String = ""
    @State private var showImporter: Bool = false
    @State private var showWiFiImport: Bool = false
    @State private var activeSavesGame: GameEntry?
    @State private var activeCheatsGame: GameEntry?
    @State private var activeSettingsGame: GameEntry?
    @State private var activeInfoGame: GameEntry?
    @State private var groupByConsole: Bool = true
    @State private var isSelecting: Bool = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var renamingGame: GameEntry?
    @State private var renameDraft: String = ""
    @State private var artworkTargetGame: GameEntry?

    private var filteredGames: [GameEntry] {
        var list = coordinator.games
        if let sys = selectedSystem {
            list = list.filter { $0.system == sys }
        }
        if let col = selectedCollection {
            list = list.filter { $0.collections?.contains(col) == true }
        }
        if favoritesOnly {
            list = list.filter(\.isFavorite)
        }
        if !searchText.isEmpty {
            list = list.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
        }
        return list
    }

    private var continueGame: GameEntry? {
        coordinator.games
            .filter { $0.lastPlayedAt != nil }
            .sorted { ($0.lastPlayedAt ?? .distantPast) > ($1.lastPlayedAt ?? .distantPast) }
            .first
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PixoraTheme.canvasBackground.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let activity = coordinator.importActivity {
                            ProgressView(activity).controlSize(.small).padding(.horizontal)
                        }
                        if let banner = coordinator.importBannerMessage {
                            ImportResultView(message: banner).padding(.horizontal)
                        }

                        if !coordinator.recentSaves.isEmpty, searchText.isEmpty, selectedSystem == nil, selectedCollection == nil, !favoritesOnly, !isSelecting {
                            RecentSavesView().padding(.horizontal)
                        } else if let recent = continueGame, searchText.isEmpty, selectedSystem == nil, selectedCollection == nil, !favoritesOnly, !isSelecting {
                            ContinuePlayingHero(
                                game: recent,
                                artworkURL: coordinator.paths.artworkURL(for: recent),
                                onResume: { Task { await coordinator.resumeLatestSave(for: recent) } },
                                onSaves: { activeSavesGame = recent }
                            )
                            .padding(.horizontal)
                        }

                        filterChips

                        if filteredGames.isEmpty {
                            EmptyLibraryView(
                                isFiltered: !searchText.isEmpty || selectedSystem != nil || selectedCollection != nil || favoritesOnly,
                                onImportTap: { selectFolder = false; showImporter = true },
                                onFolderTap: { selectFolder = true; showImporter = true },
                                onWiFiTap: { showWiFiImport = true }
                            )
                            .padding(.top, 24)
                        } else if groupByConsole && selectedSystem == nil && selectedCollection == nil && searchText.isEmpty && !favoritesOnly {
                            let activeSystems = ConsoleSystem.allCases.filter { sys in
                                filteredGames.contains(where: { $0.system == sys })
                            }
                            ForEach(activeSystems) { sys in
                                let sysGames = filteredGames.filter { $0.system == sys }
                                VStack(alignment: .leading, spacing: 12) {
                                    HStack(spacing: 8) {
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(PixoraTheme.accent(for: sys))
                                            .frame(width: 4, height: 18)
                                        Text(sys.displayName)
                                            .font(.headline)
                                            .foregroundStyle(.white)
                                        Spacer()
                                        Text("\(sysGames.count)")
                                            .font(.caption.monospacedDigit().weight(.bold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(PixoraTheme.accent(for: sys).opacity(0.22), in: Capsule())
                                            .foregroundStyle(PixoraTheme.accent(for: sys))
                                    }
                                    .padding(.horizontal)

                                    LazyVGrid(
                                        columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)],
                                        spacing: 16
                                    ) {
                                        ForEach(sysGames) { game in
                                            iosGameCard(game)
                                        }
                                    }
                                    .padding(.horizontal)
                                }
                                .padding(.bottom, 10)
                            }
                        } else {
                            LazyVGrid(
                                columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)],
                                spacing: 16
                            ) {
                                ForEach(filteredGames) { game in
                                    iosGameCard(game)
                                }
                            }
                            .padding(.horizontal)
                            .padding(.bottom, 24)
                        }
                    }
                    .padding(.top, 8)
                }
            }
            .navigationTitle("Pixora")
            .searchable(text: $searchText, prompt: "Search games...")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if isSelecting {
                        Button("Done") {
                            isSelecting = false
                            selectedIDs.removeAll()
                        }
                    } else {
                        Menu {
                            Picker("Sort", selection: $settings.librarySortOrder) {
                                ForEach(LibrarySortOrder.allCases) { order in
                                    Text(order.displayName).tag(order)
                                }
                            }
                            Divider()
                            Button {
                                isSelecting = true
                                selectedIDs.removeAll()
                            } label: {
                                Label("Select Games", systemImage: "checkmark.circle")
                            }
                            Button {
                                groupByConsole.toggle()
                            } label: {
                                Label(groupByConsole ? "Flat Grid View" : "Group by Console",
                                      systemImage: groupByConsole ? "square.grid.2x2" : "rectangle.stack")
                            }
                            Button {
                                Task { await coordinator.fetchAllMissingArtwork() }
                            } label: {
                                Label("Fetch Missing Box Art", systemImage: "photo.on.rectangle.angled")
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down.circle")
                        }
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if isSelecting {
                        Button {
                            Task {
                                await coordinator.batchSetFavorite(ids: selectedIDs, isFavorite: true)
                                isSelecting = false
                                selectedIDs.removeAll()
                            }
                        } label: {
                            Image(systemName: "star.fill")
                        }
                        .disabled(selectedIDs.isEmpty)

                        Button(role: .destructive) {
                            Task {
                                await coordinator.batchDelete(ids: selectedIDs)
                                isSelecting = false
                                selectedIDs.removeAll()
                            }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .disabled(selectedIDs.isEmpty)
                    } else {
                        Button { showWiFiImport = true } label: {
                            Image(systemName: "wifi")
                        }
                        Menu {
                            Button("Import Files") { selectFolder = false; showImporter = true }
                            Button("Import a Folder") { selectFolder = true; showImporter = true }
                        } label: {
                            Image(systemName: "plus.circle.fill").font(.title3)
                        }
                        .accessibilityLabel("Import games")
                    }
                }
            }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: selectFolder ? [.folder] : romImportContentTypes,
                allowsMultipleSelection: !selectFolder
            ) { result in
                if case .success(let urls) = result {
                    Task { await coordinator.importURLs(urls) }
                }
            }
            .sheet(item: $artworkTargetGame) { game in
                ArtworkPickerSheet(game: game)
            }
            .sheet(item: $activeSettingsGame) { game in
                GameSettingsSheet(game: game)
            }
            .sheet(item: $activeSavesGame) { game in
                SaveManagerView(game: game, isInGame: false)
            }
            .sheet(item: $activeCheatsGame) { game in
                CheatsView(game: game, isInGame: false)
            }
            .sheet(item: $activeInfoGame) { game in
                GameInfoSheet(game: game)
            }
            .sheet(isPresented: $showWiFiImport) {
                WiFiImportSheet(wifiServer: coordinator.wifiServer)
            }
            .alert("Rename Game", isPresented: Binding(
                get: { renamingGame != nil },
                set: { if !$0 { renamingGame = nil } }
            )) {
                TextField("Title", text: $renameDraft)
                Button("Save") {
                    if let game = renamingGame {
                        Task { await coordinator.renameGame(game, newTitle: renameDraft) }
                    }
                    renamingGame = nil
                }
                Button("Cancel", role: .cancel) { renamingGame = nil }
            }
        }
    }

    private func iosGameCard(_ game: GameEntry) -> some View {
        GameCardView(
            game: game,
            artworkURL: coordinator.paths.artworkURL(for: game),
            hasCore: coordinator.availableCores.contains { $0.supportedSystems.contains(game.system) },
            isSelectionMode: isSelecting,
            isSelected: selectedIDs.contains(game.id),
            onPlay: {
                if isSelecting {
                    if selectedIDs.contains(game.id) { selectedIDs.remove(game.id) }
                    else { selectedIDs.insert(game.id) }
                } else {
                    Task { await coordinator.launchGame(game) }
                }
            },
            onResumeLatest: { Task { await coordinator.resumeLatestSave(for: game) } },
            onManageSaves: { activeSavesGame = game },
            onManageCheats: { activeCheatsGame = game },
            onGameSettings: { activeSettingsGame = game },
            onShowInfo: { activeInfoGame = game },
            onToggleFavorite: { Task { await coordinator.toggleFavorite(game) } },
            onRename: {
                renameDraft = game.title
                renamingGame = game
            },
            onChangeArtwork: { artworkTargetGame = game },
            onDelete: { Task { await coordinator.deleteGame(game) } }
        )
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "All", isSelected: selectedSystem == nil && selectedCollection == nil && !favoritesOnly) {
                    selectedSystem = nil
                    selectedCollection = nil
                    favoritesOnly = false
                }
                FilterChip(title: "Favorites", icon: "star.fill", isSelected: favoritesOnly) {
                    favoritesOnly.toggle()
                }
                ForEach(coordinator.allCollections, id: \.self) { col in
                    FilterChip(title: col, icon: "folder.fill", isSelected: selectedCollection == col) {
                        selectedCollection = (selectedCollection == col) ? nil : col
                    }
                }
                ForEach(ConsoleSystem.allCases) { sys in
                    FilterChip(
                        title: sys.shortName,
                        dotColor: PixoraTheme.accent(for: sys),
                        isSelected: selectedSystem == sys
                    ) {
                        selectedSystem = (selectedSystem == sys) ? nil : sys
                    }
                }
            }
            .padding(.horizontal)
        }
    }
}

private struct IOSSavesOverviewTab: View {
    @EnvironmentObject private var coordinator: AppCoordinator
    @State private var selectedGame: GameEntry?

    var body: some View {
        NavigationStack {
            ZStack {
                PixoraTheme.canvasBackground.ignoresSafeArea()
                if coordinator.games.isEmpty {
                    ContentUnavailableView(
                        "No Game Saves Yet",
                        systemImage: "opticaldiscdrive",
                        description: Text("Import and play a game to manage in-game battery saves and instant save states.")
                    )
                } else {
                    List(coordinator.games) { game in
                        Button {
                            selectedGame = game
                        } label: {
                            HStack(spacing: 12) {
                                CartridgeCoverView(game: game, artworkURL: coordinator.paths.artworkURL(for: game))
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(game.title).font(.headline).foregroundStyle(.white)
                                    Text("\(game.system.shortName) • \(PixoraTheme.formatPlayTime(game.playTimeSeconds))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Saves")
            .sheet(item: $selectedGame) { game in
                SaveManagerView(game: game, isInGame: false)
            }
        }
    }
}
#endif

// MARK: - Reusable Library Components

private struct FilterChip: View {
    let title: String
    var icon: String? = nil
    var dotColor: Color? = nil
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let dotColor {
                    Circle().fill(dotColor).frame(width: 7, height: 7)
                }
                if let icon {
                    Image(systemName: icon).font(.caption2)
                }
                Text(title).font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(isSelected ? PixoraTheme.accentAmber : PixoraTheme.surfaceElevated)
            .foregroundStyle(isSelected ? Color.black : Color.white)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct ContinuePlayingHero: View {
    let game: GameEntry
    let artworkURL: URL?
    let onResume: () -> Void
    let onSaves: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            CartridgeCoverView(game: game, artworkURL: artworkURL)
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 4) {
                Text("CONTINUE PLAYING")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(PixoraTheme.accentAmber)
                Text(game.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(game.system.shortName) • \(PixoraTheme.formatPlayTime(game.playTimeSeconds))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(spacing: 6) {
                Button(action: onResume) {
                    Image(systemName: "play.fill")
                        .font(.subheadline)
                        .foregroundStyle(.black)
                        .frame(width: 38, height: 38)
                        .background(PixoraTheme.accentAmber, in: Circle())
                }
                .buttonStyle(.plain)

                Button(action: onSaves) {
                    Text("Saves")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(PixoraTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct GameCardView: View {
    let game: GameEntry
    let artworkURL: URL?
    let hasCore: Bool
    var isSelectionMode: Bool = false
    var isSelected: Bool = false
    let onPlay: () -> Void
    let onResumeLatest: () -> Void
    let onManageSaves: () -> Void
    let onManageCheats: () -> Void
    let onGameSettings: () -> Void
    let onShowInfo: () -> Void
    let onToggleFavorite: () -> Void
    let onRename: () -> Void
    let onChangeArtwork: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onPlay) {
                ZStack(alignment: .bottomTrailing) {
                    CartridgeCoverView(game: game, artworkURL: artworkURL)
                        .aspectRatio(CGFloat(game.system.coverAspectRatio), contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                    if isSelectionMode {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(isSelected ? PixoraTheme.accentAmber : .white.opacity(0.8))
                            .padding(8)
                    } else if !hasCore {
                        Text("Core Needed")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.75))
                            .foregroundStyle(.orange)
                            .clipShape(Capsule())
                            .padding(8)
                    }
                }
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(game.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(game.system.shortName)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(PixoraTheme.accent(for: game.system))
                    Text("•")
                        .foregroundStyle(.secondary)
                    Text(PixoraTheme.formatPlayTime(game.playTimeSeconds))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(10)
        .background(PixoraTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(isSelected ? PixoraTheme.accentAmber : Color.white.opacity(0.06), lineWidth: isSelected ? 2 : 1)
        )
        .contextMenu {
            Button { onPlay() } label: { Label("Play Game", systemImage: "play.fill") }
            Button { onResumeLatest() } label: { Label("Resume Latest Save", systemImage: "clock.arrow.circlepath") }
            Button { onManageSaves() } label: { Label("Save States & .sav", systemImage: "opticaldiscdrive") }
            if game.system.supportsCheats {
                Button { onManageCheats() } label: { Label("Cheat Codes", systemImage: "wand.and.stars") }
            }
            Button { onGameSettings() } label: { Label("Game Settings & Collections...", systemImage: "slider.horizontal.3") }
            Button { onShowInfo() } label: { Label("Game Info", systemImage: "info.circle") }
            Button { onToggleFavorite() } label: {
                Label(game.isFavorite ? "Remove Favorite" : "Add to Favorites",
                      systemImage: game.isFavorite ? "star.slash" : "star")
            }
            Divider()
            Button { onRename() } label: { Label("Rename", systemImage: "pencil") }
            Button { onChangeArtwork() } label: { Label("Change Cover Artwork...", systemImage: "photo.on.rectangle.angled") }
            Divider()
            Button(role: .destructive) { onDelete() } label: { Label("Delete from Library", systemImage: "trash") }
        }
    }
}

private struct EmptyLibraryView: View {
    let isFiltered: Bool
    let onImportTap: () -> Void
    var onFolderTap: (() -> Void)? = nil
    let onWiFiTap: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: isFiltered ? "magnifyingglass" : "gamecontroller.fill")
                .font(.system(size: 46))
                .foregroundStyle(PixoraTheme.accentAmber.opacity(0.85))

            Text(isFiltered ? "No Matching Games" : "Drop a ROM & Play Instantly")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)

            Text(isFiltered
                 ? "Try clearing your search filter or selecting another console."
                 : "Import a ROM or ZIP from Files, or send it over Wi-Fi. Your games and saves stay in your library.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)

            if !isFiltered {
                if let onFolderTap {
                    Button(action: onFolderTap) { Label("Import a Folder", systemImage: "folder") }
                }
                HStack(spacing: 12) {
                    Button(action: onImportTap) {
                        Label("Import Files", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            .background(PixoraTheme.accentAmber, in: Capsule())
                            .foregroundStyle(.black)
                    }
                    .buttonStyle(.plain)

                    Button(action: onWiFiTap) {
                        Label("Wi-Fi / URL", systemImage: "wifi")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            .background(PixoraTheme.surfaceCard, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
