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
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "md"), .genesis)
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "ch8"), .chip8)

        // .gb file with CGB flag 0xC0 promotes to .gbc
        var cgbROM = Data(repeating: 0, count: 0x200)
        cgbROM[0x143] = 0xC0
        XCTAssertEqual(ConsoleSystem.detect(fileExtension: "gb", headerData: cgbROM), .gbc)

        XCTAssertEqual(
            ROMHeaderParser.sanitizeDisplayTitle(from: "Super_Adventure (USA) (Rev 1) [!].nes"),
            "Super Adventure"
        )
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
        XCTAssertEqual(extracted[0].fileName, "demo.ch8")
        XCTAssertEqual(extracted[0].data, payload)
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
        agg.resetAll()
        XCTAssertEqual(latest, [])
    }

    // MARK: - Synthetic ZIP Builder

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
