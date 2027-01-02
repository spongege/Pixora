import XCTest
@testable import PixoraCore
@testable import PixoraInput

final class PixoraCoreTests: XCTestCase {
    private var tempRoot: URL!
    private var paths: PixoraPaths!

    override func setUpWithError() throws {
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("PixoraTests_\(UUID().uuidString)", isDirectory: true)
        paths = PixoraPaths(rootURL: tempRoot)
        try paths.ensureDirectoriesExist()
    }

    override func tearDownWithError() throws {
        if let root = tempRoot {
            try? FileManager.default.removeItem(at: root)
        }
    }

    // MARK: - System Detection & ROM Header Parsing

    func testConsoleDetectionAndSanitization() throws {
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "nes"), .nes)
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "sfc"), .snes)
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "z64"), .n64)
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "nds"), .nds)
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "chd"), .ps1)
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "md"), .genesis)
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "sms"), .sms)
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "gg"), .gg)
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "pce"), .pce)
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "ch8"), .chip8)

        // N64 big-endian header parsing
        var n64 = Data(repeating: 0, count: 0x40)
        n64[0] = 0x80; n64[1] = 0x37; n64[2] = 0x12; n64[3] = 0x40
        let n64Title = Array("SUPER PIXORA 64".utf8)
        n64.replaceSubrange(0x20..<(0x20 + n64Title.count), with: n64Title)
        let n64Meta = try ROMHeaderParser.parse(data: n64, fileName: "Super_Pixora_64 (USA).z64")
        XCTAssertEqual(n64Meta.system, .n64)
        XCTAssertEqual(n64Meta.internalHeaderTitle, "SUPER PIXORA 64")

        // Nintendo DS header parsing
        var nds = Data(repeating: 0, count: 0x20)
        let ndsTitle = Array("PIXORA DS".utf8)
        nds.replaceSubrange(0..<ndsTitle.count, with: ndsTitle)
        let ndsCode = Array("APXE".utf8)
        nds.replaceSubrange(0x0C..<0x10, with: ndsCode)
        let ndsMeta = try ROMHeaderParser.parse(data: nds, fileName: "Pixora DS (USA).nds")
        XCTAssertEqual(ndsMeta.system, .nds)
        XCTAssertEqual(ndsMeta.internalHeaderTitle, "PIXORA DS")
        XCTAssertEqual(ndsMeta.mapperInfo, "Nintendo DS • APXE")

        // IEEE CRC32 standard test vector ("123456789" -> CBF43926)
        XCTAssertEqual(ROMHeaderParser.crc32Hex(of: Data("123456789".utf8)), "CBF43926")

        // .gb file with CGB flag 0xC0 promotes to .gbc
        var cgbROM = Data(repeating: 0, count: 0x200)
        cgbROM[0x143] = 0xC0
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "gb", headerData: cgbROM), .gbc)

        XCTAssertEqual(
            ROMHeaderParser.sanitizeDisplayTitle(from: "Super_Adventure (USA) (Rev 1) [!].nes"),
            "Super Adventure"
        )
    }

    func testCheatStorePersistence() async throws {
        let store = CheatStore(paths: paths)
        let gameID = UUID()
        let added = try await store.add(gameID: gameID, name: "Infinite Lives", code: "sxiopo", format: .gameGenie)
        XCTAssertEqual(added.code, "SXIOPO")
        XCTAssertTrue(added.isEnabled)

        var list = await store.enabledCheats(for: gameID)
        XCTAssertEqual(list.count, 1)

        _ = try await store.toggle(id: added.id, gameID: gameID)
        list = await store.enabledCheats(for: gameID)
        XCTAssertTrue(list.isEmpty)

        _ = try await store.delete(id: added.id, gameID: gameID)
        let all = await store.cheats(for: gameID)
        XCTAssertTrue(all.isEmpty)
    }

    func testINESHeaderParsing() throws {
        var rom = Data(count: 16 + 16384)
        rom[0] = 0x4E; rom[1] = 0x45; rom[2] = 0x53; rom[3] = 0x1A
        rom[4] = 1    // 16KB PRG
        rom[5] = 0    // CHR-RAM
        rom[6] = 0x22 // Mapper 2 + Battery RAM
        rom[7] = 0x00

        let meta = try ROMHeaderParser.parse(data: rom, fileName: "RetroQuest (USA).nes")
        XCTAssertEqual(meta.system, .nes)
        XCTAssertEqual(meta.cleanTitle, "RetroQuest")
        XCTAssertTrue(meta.hasBatteryRAM)
        XCTAssertTrue(meta.mapperInfo?.contains("Mapper 2") == true)
    }

    func testGameBoyHeaderParsing() throws {
        var rom = Data(repeating: 0, count: 0x200)
        let titleBytes = Array("POCKET HERO".utf8)
        rom.replaceSubrange(0x134..<(0x134 + titleBytes.count), with: titleBytes)
        rom[0x143] = 0x80 // CGB compatible
        rom[0x147] = 0x13 // MBC3+RAM+Battery

        let meta = try ROMHeaderParser.parse(data: rom, fileName: "pocket_hero.gb")
        XCTAssertEqual(meta.system, .gbc)
        XCTAssertEqual(meta.internalHeaderTitle, "POCKET HERO")
        XCTAssertTrue(meta.hasBatteryRAM)
        XCTAssertEqual(meta.mapperInfo, "MBC3+RAM+Battery")
    }

    // MARK: - ZIP Extraction

    func testZipExtractorStoredArchiveAndPathSafety() throws {
        let payload = Data([0x60, 0x01, 0x12, 0x00])
        let zip = makeStoredZip(entries: [
            ("../../evil/demo.ch8", payload),
            ("__MACOSX/._demo.ch8", Data([0x00, 0x01]))
        ])

        let extracted = try ZipExtractor.extractEntries(from: zip)
        XCTAssertEqual(extracted.count, 1)
        let entry = try XCTUnwrap(extracted.first)
        XCTAssertEqual(entry.fileName, "demo.ch8")
        XCTAssertEqual(entry.relativePath, "demo.ch8")
        XCTAssertEqual(entry.data, payload)
    }

    // MARK: - Library Store & ROM Importer

    func testImportDeduplicationAndLibraryCRUD() async throws {
        let store = LibraryStore(paths: paths)
        let importer = ROMImporter(paths: paths, store: store)

        let chip8Bytes = Data([0x60, 0x04, 0x61, 0x04, 0x12, 0x04])
        let first = try await importer.importData(chip8Bytes, fileName: "Arcade_Demo (Homebrew).ch8")
        XCTAssertFalse(first.isDuplicate)
        XCTAssertEqual(first.entry.title, "Arcade Demo")
        XCTAssertEqual(first.entry.system, .chip8)

        // Importing identical bytes again must deduplicate by SHA-256
        let second = try await importer.importData(chip8Bytes, fileName: "DuplicateCopy.ch8")
        XCTAssertTrue(second.isDuplicate)
        XCTAssertEqual(second.entry.id, first.entry.id)

        // Favorite, rename, play time
        let fav = try await store.toggleFavorite(id: first.entry.id)
        XCTAssertEqual(fav?.isFavorite, true)

        let renamed = try await store.updateTitle(id: first.entry.id, title: "Arcade Deluxe")
        XCTAssertEqual(renamed?.title, "Arcade Deluxe")

        let played = try await store.recordPlaySession(id: first.entry.id, durationSeconds: 185)
        XCTAssertEqual(played?.playTimeSeconds, 185)
        XCTAssertNotNil(played?.lastPlayedAt)

        // Reload from disk verifies JSON persistence
        let store2 = LibraryStore(paths: paths)
        let reloaded = try await store2.load()
        XCTAssertEqual(reloaded.count, 1)
        XCTAssertEqual(reloaded[0].title, "Arcade Deluxe")

        // Delete removes ROM file
        let romURL = paths.romURL(for: first.entry)
        XCTAssertTrue(FileManager.default.fileExists(atPath: romURL.path))
        try await store2.delete(id: first.entry.id, deleteFiles: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: romURL.path))
    }

    // MARK: - Save Manager (Battery SRAM + Compressed Save States + Lock Protection)

    func testSaveManagerBatteryAndCompressedStates() async throws {
        let saveManager = SaveManager(paths: paths)
        let game = GameEntry(
            title: "Test Quest",
            system: .gb,
            romRelativePath: "gb/test.gb",
            originalFileName: "test.gb",
            sha256: String(repeating: "a", count: 64),
            fileSizeBytes: 32768
        )

        // Battery RAM write + .bak backup rotation
        let sram1 = Data(repeating: 0x11, count: 8192)
        let sram2 = Data(repeating: 0x22, count: 8192)
        try await saveManager.saveBatterySave(sram1, for: game)
        try await saveManager.saveBatterySave(sram2, for: game)
        try await saveManager.saveBatterySave(sram2, for: game)

        let loadedSRAM = await saveManager.loadBatterySave(for: game)
        XCTAssertEqual(loadedSRAM, sram2)
        let backupURL = paths.batterySaveURL(for: game).appendingPathExtension("bak")
        XCTAssertEqual(try Data(contentsOf: backupURL), sram1)

        // Instant Save State with compressible payload + thumbnail
        let rawState = Data(repeating: 0x5A, count: 32768)
        let fakeThumb = Data([0x89, 0x50, 0x4E, 0x47])
        let record = try await saveManager.saveState(
            game: game,
            slot: 1,
            label: "Before Boss",
            coreID: "pixora.builtin.gb",
            rawState: rawState,
            thumbnailPNG: fakeThumb
        )
        XCTAssertLessThan(record.sizeBytes, Int64(rawState.count)) // Verified zlib compression

        let restored = try await saveManager.loadState(
            record: record,
            expectedGame: game,
            expectedCoreID: "pixora.builtin.gb"
        )
        XCTAssertEqual(restored, rawState)

        // Incompatible core rejected
        do {
            _ = try await saveManager.loadState(record: record, expectedGame: game, expectedCoreID: "other.core")
            XCTFail("Expected incompatibleCore error")
        } catch let err as SaveManagerError {
            if case .incompatibleCore = err {} else { XCTFail("Wrong error: \(err)") }
        }

        // Lock protection prevents overwrite and deletion
        let locked = try await saveManager.toggleLock(record: record)
        XCTAssertTrue(locked.isLocked)
        do {
            try await saveManager.deleteState(locked)
            XCTFail("Expected stateIsLocked error")
        } catch let err as SaveManagerError {
            if case .stateIsLocked = err {} else { XCTFail("Wrong error: \(err)") }
        }

        let unlocked = try await saveManager.toggleLock(record: locked)
        XCTAssertFalse(unlocked.isLocked)
        try await saveManager.deleteState(unlocked)
        let remaining = await saveManager.listSaveStates(for: game.id)
        XCTAssertTrue(remaining.isEmpty)
    }

    // MARK: - Input Mapping & Aggregation

    @MainActor
    func testKeyboardAndInputAggregation() {
        var mapping = KeyboardMapping()
        XCTAssertEqual(mapping.action(forKeyCode: 126), .button(.up))
        XCTAssertEqual(mapping.action(forKeyCode: 49), .fastForward)
        mapping.setKeyCode(13, for: .up)
        XCTAssertEqual(mapping.action(forKeyCode: 13), .button(.up))

        let agg = InputAggregator()
        var latest: ControllerState = []
        agg.onCombinedStateChanged = { state, player in
            if player == 0 { latest = state }
        }
        agg.updateTouch([.left, .a])
        agg.updateKeyboard(button: .b, pressed: true)
        XCTAssertEqual(latest, [.left, .a, .b])

        XCTAssertTrue(agg.toggleSustained(.r))
        XCTAssertTrue(latest.contains(.r))
        XCTAssertTrue(agg.toggleTurbo(.a))
        XCTAssertTrue(agg.isTurbo(.a))

        var latestAnalog: AnalogStickState = .zero
        agg.onAnalogStateChanged = { analog, player in
            if player == 0 { latestAnalog = analog }
        }
        agg.updateTouchAnalog(AnalogStickState(lx: 24000, ly: -12000))
        XCTAssertEqual(latestAnalog.lx, 24000)
        XCTAssertEqual(latestAnalog.ly, -12000)

        agg.resetAll()
        XCTAssertEqual(latest, [])
        XCTAssertEqual(latestAnalog, .zero)
        XCTAssertTrue(agg.turboButtons.isEmpty)

        // Hardware controller button mapping + Nintendo A/B swap
        var ctrlMap = ControllerButtonMapping()
        XCTAssertEqual(ctrlMap.retroButton(for: .faceA), .b)
        XCTAssertEqual(ctrlMap.retroButton(for: .faceB), .a)
        ctrlMap.swapABXY = true
        XCTAssertEqual(ctrlMap.retroButton(for: .faceA), .a)
        XCTAssertEqual(ctrlMap.retroButton(for: .faceB), .b)
        ctrlMap.set(.start, for: .l3)
        XCTAssertEqual(ctrlMap.retroButton(for: .l3), .start)
    }

    func testPerGameOverridesCollectionsAndSync() async throws {
        let store = LibraryStore(paths: paths)
        let importer = ROMImporter(paths: paths, store: store)
        let res = try await importer.importData(Data([0x60, 0x01, 0x12, 0x00]), fileName: "SyncTest.ch8")

        let overrides = GameOverrides(videoFilter: .crt, aspectMode: .integerScale, fastForwardMultiplier: 4)
        let updated = try await store.updateOverrides(id: res.entry.id, overrides: overrides)
        XCTAssertEqual(updated?.overrides?.videoFilter, .crt)
        XCTAssertEqual(updated?.overrides?.fastForwardMultiplier, 4)

        _ = try await store.setCollections(id: res.entry.id, collections: ["RPGs", "Commute", "RPGs"])
        let cols = await store.allCollectionNames()
        XCTAssertEqual(cols, ["Commute", "RPGs"])

        // Custom skin manager round-trip
        let skinMgr = SkinManager(paths: paths)
        let skin = CustomSkinDescriptor(name: "Cyber Amber", deckHex: "#101218", buttonAHex: "#FFAA00")
        try skinMgr.saveDescriptor(skin)
        XCTAssertEqual(skinMgr.listCustomSkins().first?.name, "Cyber Amber")

        // Bidirectional Sync & Backup test
        let remoteDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PixoraRemoteSync_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: remoteDir) }

        let saveMgr = SaveManager(paths: paths)
        try await saveMgr.saveBatterySave(Data(repeating: 0x77, count: 512), for: res.entry)

        let syncMgr = LibrarySyncManager(paths: paths)
        let report1 = try await syncMgr.sync(with: remoteDir, includeROMs: false)
        XCTAssertGreaterThanOrEqual(report1.uploadedFiles, 1)

        // Second sync with no changes skips
        let report2 = try await syncMgr.sync(with: remoteDir, includeROMs: false)
        XCTAssertEqual(report2.uploadedFiles, 0)
        XCTAssertEqual(report2.downloadedFiles, 0)

        let backupDir = try await syncMgr.createLocalBackupSnapshot()
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupDir.path))
    }

    // MARK: - Synthetic ZIP Builder

    func testInboxKeepsFailedAndUnrelatedFilesAndDeduplicatesConcurrentImports() async throws {
        let group = paths.inboxDirectory.appendingPathComponent("Weekend")
        try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
        let good = group.appendingPathComponent("Puzzle.ch8")
        let bad = group.appendingPathComponent("Broken.nes")
        let notes = group.appendingPathComponent("notes.txt")
        let bytes = Data([0x60, 1, 0x12, 0])
        try bytes.write(to: good)
        try Data().write(to: bad)
        try Data("keep me".utf8).write(to: notes)
        let store = LibraryStore(paths: paths)
        let importer = ROMImporter(paths: paths, store: store)
        async let inbox = importer.scanInbox()
        async let second = importer.importData(bytes, fileName: "Other.ch8")
        let (summary, other) = try await (inbox, second)
        XCTAssertNil(summary.singlePlayableGame)
        XCTAssertEqual(summary.failed.map(\.fileName), ["Broken.nes"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: good.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bad.path))
        XCTAssertEqual(try String(contentsOf: notes), "keep me")
        let games = await store.allGames()
        XCTAssertEqual(games.map(\.id), [other.entry.id])
        let link = try XCTUnwrap(GameLaunchLink.url(for: other.entry))
        XCTAssertEqual(GameLaunchLink.digest(from: link), other.entry.sha256)
        XCTAssertNil(GameLaunchLink.digest(from: URL(string: "pixora://play/bad")!))
    }

    func testAutoSaveRotationPreservesLockedStatesAndThumbnails() async throws {
        let manager = SaveManager(paths: paths)
        let game = GameEntry(title: "Puzzle", system: .chip8, romRelativePath: "chip8/demo.ch8",
                             originalFileName: "demo.ch8", sha256: String(repeating: "a", count: 64), fileSizeBytes: 4)
        func checkpoint(_ value: UInt8) async throws -> SaveStateRecord {
            try await manager.saveState(game: game, slot: SaveStateRecord.autoSaveSlot, coreID: "test",
                                        rawState: Data([value]), thumbnailPNG: Data([value]))
        }
        let first = try await checkpoint(1)
        let second = try await checkpoint(2)
        let third = try await checkpoint(3)
        var states = await manager.listSaveStates(for: game.id)
        XCTAssertEqual(states.map(\.id), [third.id, second.id])
        let firstFile = await manager.stateFileURL(for: first)
        XCTAssertFalse(FileManager.default.fileExists(atPath: firstFile.path))
        let previous = try await manager.loadState(record: states[1], expectedGame: game, expectedCoreID: "test")
        XCTAssertEqual(previous, Data([2]))
        _ = try await manager.toggleLock(record: second)
        let fourth = try await checkpoint(4)
        states = await manager.listSaveStates(for: game.id)
        XCTAssertEqual(states.filter(\.isAutoSave).map(\.id), [fourth.id, third.id])
        XCTAssertTrue(states.contains { $0.id == second.id && $0.isLocked && $0.slot > 0 })
        let recent = await manager.recentCheckpoints(for: [game], limit: 3)
        XCTAssertEqual(recent.first?.state.id, fourth.id)
    }

    func testDiscPlaylistImportsOnceAndKeepsRelativeTracks() async throws {
        let store = LibraryStore(paths: paths)
        let importer = ROMImporter(paths: paths, store: store)
        let folder = tempRoot.appendingPathComponent("Selected")
        let files = [
            ("Weekend.m3u", Data("#EXTM3U\nDiscs/Disc 1.cue\nDisc2.chd\n".utf8)),
            ("Discs/Disc 1.cue", Data("FILE \"Track 01.bin\" BINARY\n  TRACK 01 MODE2/2352\n".utf8)),
            ("Discs/Track 01.bin", Data(repeating: 0x32, count: 2352)),
            ("Disc2.chd", Data([0x12, 0x34]))
        ]
        for (name, data) in files {
            let url = folder.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        let first = await importer.importURLs([folder])
        XCTAssertTrue(first.failed.isEmpty)
        XCTAssertEqual(first.imported.count, 1)
        let game = try XCTUnwrap(first.singlePlayableGame)
        let index = paths.romURL(for: game)
        let track = index.deletingLastPathComponent().appendingPathComponent("Discs/Track 01.bin")
        try FileManager.default.removeItem(at: track)
        XCTAssertEqual(GameReadiness.check(game, paths: paths), .discFile("Discs/Track 01.bin"))
        let originalTrack = folder.appendingPathComponent("Discs/Track 01.bin")
        try Data([0x99]).write(to: originalTrack)
        do { try await importer.repair(game, from: folder); XCTFail("Wrong edition must not replace library files") } catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: track.path))
        try files[2].1.write(to: originalTrack)
        try await importer.repair(game, from: folder)
        XCTAssertEqual(GameReadiness.check(game, paths: paths), .ready)
        try FileManager.default.removeItem(at: folder)
        for (name, original) in files {
            XCTAssertEqual(try Data(contentsOf: index.deletingLastPathComponent().appendingPathComponent(name)), original)
        }
        try FileManager.default.removeItem(at: track)
        let zipped = makeStoredZip(entries: files.map { ("Outer/" + $0.0, $0.1) })
        let second = await importer.importUploadedBytes(zipped, fileName: "Weekend.zip")
        XCTAssertTrue(second.failed.isEmpty)
        XCTAssertEqual(second.duplicates.map(\.id), [game.id])
        XCTAssertEqual(try Data(contentsOf: track), files[2].1)
        let incomplete = await importer.importUploadedBytes(makeStoredZip(entries: [files[1]]), fileName: "Incomplete.zip")
        XCTAssertNil(incomplete.singlePlayableGame)
        XCTAssertTrue(incomplete.failed.contains { $0.reason.contains("Track 01.bin") })
        try await store.delete(id: game.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: index.deletingLastPathComponent().path))
    }

    private func makeStoredZip(entries: [(String, Data)]) -> Data {
        var archive = Data()
        var centralDir = Data()

        for (name, data) in entries {
            let nameBytes = Data(name.utf8)
            let localOffset = UInt32(archive.count)

            // Local file header
            appendLE32(&archive, 0x04034B50)
            appendLE16(&archive, 20)
            appendLE16(&archive, 0)
            appendLE16(&archive, 0) // Store
            appendLE16(&archive, 0)
            appendLE16(&archive, 0)
            appendLE32(&archive, 0)
            appendLE32(&archive, UInt32(data.count))
            appendLE32(&archive, UInt32(data.count))
            appendLE16(&archive, UInt16(nameBytes.count))
            appendLE16(&archive, 0)
            archive.append(nameBytes)
            archive.append(data)

            // Central directory header
            appendLE32(&centralDir, 0x02014B50)
            appendLE16(&centralDir, 20)
            appendLE16(&centralDir, 20)
            appendLE16(&centralDir, 0)
            appendLE16(&centralDir, 0)
            appendLE16(&centralDir, 0)
            appendLE16(&centralDir, 0)
            appendLE32(&centralDir, 0)
            appendLE32(&centralDir, UInt32(data.count))
            appendLE32(&centralDir, UInt32(data.count))
            appendLE16(&centralDir, UInt16(nameBytes.count))
            appendLE16(&centralDir, 0)
            appendLE16(&centralDir, 0)
            appendLE16(&centralDir, 0)
            appendLE16(&centralDir, 0)
            appendLE32(&centralDir, 0)
            appendLE32(&centralDir, localOffset)
            centralDir.append(nameBytes)
        }

        let cdOffset = UInt32(archive.count)
        archive.append(centralDir)

        // End of central directory
        appendLE32(&archive, 0x06054B50)
        appendLE16(&archive, 0)
        appendLE16(&archive, 0)
        appendLE16(&archive, UInt16(entries.count))
        appendLE16(&archive, UInt16(entries.count))
        appendLE32(&archive, UInt32(centralDir.count))
        appendLE32(&archive, cdOffset)
        appendLE16(&archive, 0)
        return archive
    }

    private func appendLE16(_ d: inout Data, _ v: UInt16) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
    }

    private func appendLE32(_ d: inout Data, _ v: UInt32) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
    }
}
