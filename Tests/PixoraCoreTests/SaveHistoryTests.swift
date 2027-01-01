import XCTest
@testable import PixoraCore
@testable import PixoraEmulation

final class SaveHistoryTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private func game() -> GameEntry {
        GameEntry(title: "Test", system: .gb, romRelativePath: "gb/test.gb", originalFileName: "test.gb",
                  sha256: String(repeating: "a", count: 64), fileSizeBytes: 32768)
    }
    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    func testBatteryMigrationRetentionAndReversibleRestore() async throws {
        let paths = PixoraPaths(rootURL: root)
        let save = SaveManager(paths: paths), game = game()
        try paths.ensureDirectoriesExist()
        let live = paths.batterySaveURL(for: game)
        try Data([1]).write(to: live.appendingPathExtension("bak"))
        try Data([2]).write(to: live)
        let migrated = try await save.versions(for: game)
        XCTAssertEqual(migrated.count, 1)
        let version = try XCTUnwrap(migrated.first)
        _ = try await save.restore(version, for: game)
        XCTAssertEqual(try Data(contentsOf: live), Data([1]))
        let after = try await save.versions(for: game)
        let displaced = try XCTUnwrap(after.first { $0.id != version.id })
        XCTAssertEqual(displaced.capturedFrom, SaveHistory.thisDevice)
        _ = try await save.restore(displaced, for: game)
        XCTAssertEqual(try Data(contentsOf: live), Data([2]))
        for byte in (3...25) { try await save.saveBatterySave(Data([UInt8(byte)]), for: game) }
        try await save.deleteBatterySave(for: game)
        let reopened = SaveManager(paths: paths)
        let retained = try await reopened.versions(for: game)
        XCTAssertEqual(retained.count, 12)
        XCTAssertFalse(FileManager.default.fileExists(atPath: live.path))
        XCTAssertTrue(retained.contains { $0.id == SaveHistory.digest(Data([25])) })
    }

    func testArchivedStateRestoresToNewSlotWithPreviewAndLockIntact() async throws {
        let paths = PixoraPaths(rootURL: root), game = game()
        let save = SaveManager(paths: paths)
        let original = Data(repeating: 7, count: 8000), image = Data([137,80,78,71])
        _ = try await save.saveState(game: game, slot: 0, label: "River", coreID: "test",
                                     rawState: original, thumbnailPNG: image)
        let next = try await save.saveState(game: game, slot: 0, coreID: "test", rawState: Data([9]))
        _ = try await save.toggleLock(record: next)
        let history = try await save.versions(for: game)
        let version = try XCTUnwrap(history.first)
        let result = try await save.restore(version, for: game)
        let recovered = try XCTUnwrap(result)
        XCTAssertEqual(recovered.slot, 1)
        let payload = try await save.loadState(record: recovered, expectedGame: game, expectedCoreID: "test")
        XCTAssertEqual(payload, original)
        let preview = await save.thumbnailURL(for: recovered)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(preview)), image)
        let locks = await save.listSaveStates(for: game.id)
        XCTAssertTrue(locks.contains { $0.id == next.id && $0.isLocked })
        let archive = try SaveHistory(paths: paths).location(version, game: game)
        try Data([0]).write(to: archive.appendingPathComponent("save"))
        do { _ = try await save.restore(version, for: game); XCTFail("Corrupt snapshot was accepted") } catch {}
        let remaining = await save.listSaveStates(for: game.id)
        XCTAssertEqual(remaining.count, 2)
    }

    func testUnreadableLiveIndexIsNotReplaced() async throws {
        let paths = PixoraPaths(rootURL: root), game = game()
        let save = SaveManager(paths: paths)
        let record = try await save.saveState(game: game, slot: 0, coreID: "test", rawState: Data([1]))
        let index = paths.saveStateDirectory(for: game.id).appendingPathComponent("states.json")
        try Data([0]).write(to: index)
        do {
            _ = try await save.saveState(game: game, slot: 0, coreID: "test", rawState: Data([2]))
            XCTFail("An unreadable live index must survive a failed write")
        } catch {}
        let bytes = try await save.loadState(record: record, expectedGame: game, expectedCoreID: "test")
        XCTAssertEqual(bytes, Data([1]))
        XCTAssertEqual(try Data(contentsOf: index), Data([0]))
    }

    func testGameBoyRunsFromRestoredStateAndCartridgeMemory() async throws {
        let paths = PixoraPaths(rootURL: root)
        let saves = SaveManager(paths: paths), game = game()
        var rom = Data(repeating: 0, count: 32768)
        rom[0x147] = 3
        rom[0x149] = 2
        rom[0x100] = 0x18
        rom[0x101] = 0xfe
        let core = GameBoyCore()
        defer { core.shutdown() }
        try core.loadROM(url: root.appendingPathComponent("test.gb"), data: rom)
        let first = Data(repeating: 0x11, count: 8192), second = Data(repeating: 0x22, count: 8192)
        for ram in [first, second] {
            core.importBatteryRAM(ram)
            core.stepFrame(audioRing: nil)
            try await saves.saveBatterySave(ram, for: game)
            _ = try await saves.saveState(game: game, slot: 0, coreID: core.coreID,
                                          rawState: try core.saveState(), thumbnailPNG: core.captureSnapshot()?.encodePNG())
        }
        let versions = try await saves.versions(for: game)
        let state = try XCTUnwrap(versions.first { $0.kind == .state })
        let result = try await saves.restore(state, for: game)
        let restored = try XCTUnwrap(result)
        let bytes = try await saves.loadState(record: restored, expectedGame: game, expectedCoreID: core.coreID)
        try core.loadState(bytes)
        core.stepFrame(audioRing: nil)
        XCTAssertEqual(core.exportBatteryRAM(), first)
        let battery = try XCTUnwrap(versions.first { $0.kind == .battery })
        _ = try await saves.restore(battery, for: game)
        let disk = await saves.loadBatterySave(for: game)
        core.reset()
        core.importBatteryRAM(try XCTUnwrap(disk))
        core.stepFrame(audioRing: nil)
        XCTAssertEqual(core.exportBatteryRAM(), first)
    }

    func testTwoIndependentLibrariesRetainConflictingProgressAtTheSameTime() async throws {
        let a = PixoraPaths(rootURL: root.appendingPathComponent("Mac"))
        let b = PixoraPaths(rootURL: root.appendingPathComponent("Phone"))
        let share = root.appendingPathComponent("Share")
        let gameA = game(), gameB = game()
        XCTAssertNotEqual(gameA.id, gameB.id)
        let left = SaveManager(paths: a), right = SaveManager(paths: b)
        let syncA = LibrarySyncManager(paths: a, saveManager: left)
        let syncB = LibrarySyncManager(paths: b, saveManager: right)
        try await left.saveBatterySave(Data([1,2]), for: gameA)
        try await right.saveBatterySave(Data([3,4]), for: gameB)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        for url in [a.batterySaveURL(for: gameA), b.batterySaveURL(for: gameB)] {
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }
        _ = try await left.saveState(game: gameA, slot: 0, label: "Mac", coreID: "test", rawState: Data([1]))
        _ = try await right.saveState(game: gameB, slot: 0, label: "Phone", coreID: "test", rawState: Data([2]))
        _ = try await syncA.sync(with: share, games: [gameA])
        _ = try await syncB.sync(with: share, games: [gameB])
        _ = try await syncA.sync(with: share, games: [gameA])
        let history = try await left.versions(for: gameA)
        XCTAssertEqual(history.filter { $0.kind == .battery }.count, 2)
        let foreign = try XCTUnwrap(history.first { $0.label == "Phone" })
        let result = try await left.restore(foreign, for: gameA)
        let recovered = try XCTUnwrap(result)
        let payload = try await left.loadState(record: recovered, expectedGame: gameA, expectedCoreID: "test")
        XCTAssertEqual(payload, Data([2]))
        XCTAssertEqual(try Data(contentsOf: a.batterySaveURL(for: gameA)), try Data(contentsOf: b.batterySaveURL(for: gameB)))
    }
}
