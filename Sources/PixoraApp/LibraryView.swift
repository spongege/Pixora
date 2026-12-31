import SwiftUI
import UniformTypeIdentifiers
import PixoraCore
import PixoraEmulation

// MARK: - Shared Library Helpers

private enum SidebarSection: Hashable {
    case allGames
    case recentlyPlayed
    case favorites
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
    @State private var isDropTargeted: Bool = false
    @State private var activeSavesGame: GameEntry?
    @State private var renamingGame: GameEntry?
    @State private var renameDraft: String = ""
    @State private var artworkTargetGame: GameEntry?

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

                Section("Systems") {
                    ForEach(ConsoleSystem.allCases) { sys in
                        let count = coordinator.games.filter { $0.system == sys }.count
                        let ready = coordinator.coreRegistry.hasAvailableCore(for: sys)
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
                SettingsView()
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
        .background(
            Color.clear
                .fileImporter(
                    isPresented: Binding(
                        get: { artworkTargetGame != nil },
                        set: { if !$0 { artworkTargetGame = nil } }
                    ),
                    allowedContentTypes: [.image],
                    allowsMultipleSelection: false
                ) { result in
                    if case .success(let urls) = result, let url = urls.first, let target = artworkTargetGame {
                        Task { await coordinator.setArtwork(for: target, imageURL: url) }
                    }
                    artworkTargetGame = nil
                }
        )
        .sheet(item: $activeSavesGame) { game in
            SaveManagerView(game: game, isInGame: false)
                .frame(minWidth: 560, minHeight: 460)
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
        case .system(let sys): return sys.displayName
        case .settings: return "Settings"
        }
    }

    private var libraryGridBody: some View {
        ZStack {
            PixoraTheme.canvasBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                if let banner = coordinator.importBannerMessage {
                    importBanner(banner)
                }

                if filteredGames.isEmpty {
                    EmptyLibraryView(
                        isFiltered: !searchText.isEmpty || (selection != .allGames),
                        onImportTap: { showImporter = true }
                    )
                } else {
                    ScrollView {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 165, maximum: 210), spacing: 18)],
                            spacing: 20
                        ) {
                            ForEach(filteredGames) { game in
                                GameCardView(
                                    game: game,
                                    artworkURL: coordinator.paths.artworkURL(for: game),
                                    hasCore: coordinator.coreRegistry.hasAvailableCore(for: game.system),
                                    onPlay: { Task { await coordinator.launchGame(game) } },
                                    onManageSaves: { activeSavesGame = game },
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
                Menu {
                    Picker("Sort By", selection: $settings.librarySortOrder) {
                        ForEach(LibrarySortOrder.allCases) { order in
                            Text(order.displayName).tag(order)
                        }
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }

                Button {
                    showImporter = true
                } label: {
                    Label("Import ROMs", systemImage: "plus.circle.fill")
                }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleFileDrop(providers)
        }
    }

    private func importBanner(_ message: String) -> some View {
        HStack {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(PixoraTheme.accentMint)
            Text(message)
                .font(.subheadline)
            Spacer()
            Button {
                coordinator.importBannerMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(PixoraTheme.surfaceElevated)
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

    @State private var selectedSystem: ConsoleSystem? = nil
    @State private var favoritesOnly: Bool = false
    @State private var searchText: String = ""
    @State private var showImporter: Bool = false
    @State private var activeSavesGame: GameEntry?
    @State private var renamingGame: GameEntry?
    @State private var renameDraft: String = ""
    @State private var artworkTargetGame: GameEntry?

    private var filteredGames: [GameEntry] {
        var list = coordinator.games
        if let sys = selectedSystem {
            list = list.filter { $0.system == sys }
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
                        if let banner = coordinator.importBannerMessage {
                            HStack {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(PixoraTheme.accentMint)
                                Text(banner).font(.footnote)
                                Spacer()
                                Button { coordinator.importBannerMessage = nil } label: {
                                    Image(systemName: "xmark").font(.caption2)
                                }
                            }
                            .padding(12)
                            .background(PixoraTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 12))
                            .padding(.horizontal)
                        }

                        if let recent = continueGame, searchText.isEmpty, selectedSystem == nil, !favoritesOnly {
                            ContinuePlayingHero(
                                game: recent,
                                artworkURL: coordinator.paths.artworkURL(for: recent),
                                onResume: { Task { await coordinator.launchGame(recent) } },
                                onSaves: { activeSavesGame = recent }
                            )
                            .padding(.horizontal)
                        }

                        filterChips

                        if filteredGames.isEmpty {
                            EmptyLibraryView(
                                isFiltered: !searchText.isEmpty || selectedSystem != nil || favoritesOnly,
                                onImportTap: { showImporter = true }
                            )
                            .padding(.top, 24)
                        } else {
                            LazyVGrid(
                                columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)],
                                spacing: 16
                            ) {
                                ForEach(filteredGames) { game in
                                    GameCardView(
                                        game: game,
                                        artworkURL: coordinator.paths.artworkURL(for: game),
                                        hasCore: coordinator.coreRegistry.hasAvailableCore(for: game.system),
                                        onPlay: { Task { await coordinator.launchGame(game) } },
                                        onManageSaves: { activeSavesGame = game },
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
                    Menu {
                        Picker("Sort", selection: $settings.librarySortOrder) {
                            ForEach(LibrarySortOrder.allCases) { order in
                                Text(order.displayName).tag(order)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showImporter = true } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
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
            .background(
                Color.clear
                    .fileImporter(
                        isPresented: Binding(
                            get: { artworkTargetGame != nil },
                            set: { if !$0 { artworkTargetGame = nil } }
                        ),
                        allowedContentTypes: [.image],
                        allowsMultipleSelection: false
                    ) { result in
                        if case .success(let urls) = result, let url = urls.first, let target = artworkTargetGame {
                            Task { await coordinator.setArtwork(for: target, imageURL: url) }
                        }
                        artworkTargetGame = nil
                    }
            )
            .sheet(item: $activeSavesGame) { game in
                SaveManagerView(game: game, isInGame: false)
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

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "All", isSelected: selectedSystem == nil && !favoritesOnly) {
                    selectedSystem = nil
                    favoritesOnly = false
                }
                FilterChip(title: "Favorites", icon: "star.fill", isSelected: favoritesOnly) {
                    favoritesOnly.toggle()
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
    let onPlay: () -> Void
    let onManageSaves: () -> Void
    let onToggleFavorite: () -> Void
    let onRename: () -> Void
    let onChangeArtwork: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onPlay) {
                ZStack(alignment: .bottomTrailing) {
                    CartridgeCoverView(game: game, artworkURL: artworkURL)
                        .aspectRatio(1.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                    if !hasCore {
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
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
        .contextMenu {
            Button { onPlay() } label: { Label("Play Game", systemImage: "play.fill") }
            Button { onManageSaves() } label: { Label("Manage Saves", systemImage: "opticaldiscdrive") }
            Button { onToggleFavorite() } label: {
                Label(game.isFavorite ? "Remove Favorite" : "Add to Favorites",
                      systemImage: game.isFavorite ? "star.slash" : "star")
            }
            Divider()
            Button { onRename() } label: { Label("Rename", systemImage: "pencil") }
            Button { onChangeArtwork() } label: { Label("Set Cover Artwork...", systemImage: "photo") }
            Divider()
            Button(role: .destructive) { onDelete() } label: { Label("Delete from Library", systemImage: "trash") }
        }
    }
}

private struct EmptyLibraryView: View {
    let isFiltered: Bool
    let onImportTap: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: isFiltered ? "magnifyingglass" : "gamecontroller.fill")
                .font(.system(size: 46))
                .foregroundStyle(PixoraTheme.accentAmber.opacity(0.85))

            Text(isFiltered ? "No Matching Games" : "Your Handheld Library is Empty")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)

            Text(isFiltered
                 ? "Try clearing your search filter or selecting another console."
                 : "Pixora ships without built-in ROMs. Import your own .nes, .gb, .gbc, .ch8, .gba, .sfc, .md, or .zip files to start playing.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            if !isFiltered {
                Button(action: onImportTap) {
                    Label("Import ROMs or ZIP", systemImage: "plus.circle.fill")
                        .font(.headline)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .background(PixoraTheme.accentAmber, in: Capsule())
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
