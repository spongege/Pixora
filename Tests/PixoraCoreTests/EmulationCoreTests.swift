import XCTest
@testable import PixoraCore
@testable import PixoraEmulation
import PixoraCCores

final class EmulationCoreTests: XCTestCase {
    @MainActor
    func testResumingCorruptCheckpointDoesNotStartOrReplaceIt() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = PixoraPaths(rootURL: root)
        let store = LibraryStore(paths: paths)
        let importer = ROMImporter(paths: paths, store: store)
        let saves = SaveManager(paths: paths)
        let game = try await importer.importData(Data([0x60, 1, 0x12, 0]), fileName: "Demo.ch8").entry
        let session = EmulationSession(paths: paths, store: store, saveManager: saves, cheatStore: CheatStore(paths: paths),
                                       registry: CoreRegistry(paths: paths), settings: AppSettings(defaults: UserDefaults(suiteName: UUID().uuidString)!))
        try await session.loadAndStart(game: game)
        await session.stop(autoSave: true)
        let records = await saves.listSaveStates(for: game.id)
        let state = try XCTUnwrap(records.first)
        let file = await saves.stateFileURL(for: state)
        try Data([0]).write(to: file)
        do {
            try await session.loadAndStart(game: game, resumeRecord: state)
            XCTFail("Explicit restore must report a damaged state")
        } catch {
            XCTAssertFalse(session.state.isActive)
            XCTAssertNil(session.activeGame)
        }
        XCTAssertEqual(try Data(contentsOf: file), Data([0]))
    }

    func testChip8CoreExecutionAndPNGThumbnail() throws {
        let rom = Data([
            0x60, 0x04, 0x61, 0x04, 0x62, 0x08, 0xF2, 0x29,
            0xD0, 0x15, 0x12, 0x0A
        ])
        let core = Chip8Core()
        try core.loadROM(url: URL(fileURLWithPath: "/tmp/demo.ch8"), data: rom)
        core.stepFrame(audioRing: nil)

        let snap = try XCTUnwrap(core.captureSnapshot())
        XCTAssertEqual(snap.width, 128)
        XCTAssertEqual(snap.height, 64)

        let png = try XCTUnwrap(snap.encodePNG())
        XCTAssertTrue(png.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47])) // Valid PNG header

        let saved = try core.saveState()
        core.reset()
        try core.loadState(saved)
        core.shutdown()
    }

    func testGameBoyCoreBatteryAndStateRoundTrip() throws {
        var rom = Data(repeating: 0, count: 32768)
        rom[0x143] = 0x80 // CGB
        rom[0x147] = 0x03 // MBC1 + RAM + Battery
        rom[0x149] = 0x02 // 8KB SRAM

        // Enable SRAM and write 0xAB to 0xA000
        let prog: [UInt8] = [
            0x3E, 0x0A, 0xEA, 0x00, 0x00,
            0x3E, 0xAB, 0xEA, 0x00, 0xA0,
            0x18, 0xFE
        ]
        rom.replaceSubrange(0x0100..<(0x0100 + prog.count), with: prog)

        let core = GameBoyCore()
        try core.loadROM(url: URL(fileURLWithPath: "/tmp/test.gbc"), data: rom)
        XCTAssertEqual(core.system, .gbc)

        core.stepFrame(audioRing: nil)
        XCTAssertTrue(core.isBatteryRAMDirty)
        let sram = try XCTUnwrap(core.exportBatteryRAM())
        XCTAssertEqual(sram[0], 0xAB)

        let state = try core.saveState()
        core.importBatteryRAM(Data(repeating: 0, count: 8192))
        XCTAssertEqual(core.exportBatteryRAM()?.first, 0x00)

        try core.loadState(state)
        XCTAssertEqual(core.exportBatteryRAM()?.first, 0xAB)
        core.shutdown()
    }

    func testNESCoreControllerAndStateRoundTrip() throws {
        var rom = Data(repeating: 0, count: 16 + 16384 + 8192)
        rom[0] = 0x4E; rom[1] = 0x45; rom[2] = 0x53; rom[3] = 0x1A
        rom[4] = 1; rom[5] = 1; rom[6] = 0x03 // Battery + Vertical

        // Strobe $4016, read A button bit -> store to $6000, loop
        let prog: [UInt8] = [
            0xA9, 0x01, 0x8D, 0x16, 0x40,
            0xA9, 0x00, 0x8D, 0x16, 0x40,
            0xAD, 0x16, 0x40, 0x29, 0x01,
            0x8D, 0x00, 0x60,
            0x4C, 0x00, 0xC0
        ]
        rom.replaceSubrange(16..<(16 + prog.count), with: prog)
        // RESET vector -> $C000
        rom[16 + 0x3FFC] = 0x00
        rom[16 + 0x3FFD] = 0xC0

        let core = NESCore()
        try core.loadROM(url: URL(fileURLWithPath: "/tmp/test.nes"), data: rom)
        core.setInput([.a], player: 0)
        core.stepFrame(audioRing: nil)

        XCTAssertTrue(core.isBatteryRAMDirty)
        XCTAssertEqual(core.exportBatteryRAM()?.first, 0x01)

        let state = try core.saveState()
        core.setInput([], player: 0)
        core.stepFrame(audioRing: nil)
        XCTAssertEqual(core.exportBatteryRAM()?.first, 0x00)

        try core.loadState(state)
        XCTAssertEqual(core.exportBatteryRAM()?.first, 0x01)
        core.shutdown()
    }

    func testRewindBufferAndFrameExchange() {
        let rewind = RewindBuffer(maxBytes: 100, maxSnapshots: 5)
        rewind.push(Data(repeating: 1, count: 40))
        rewind.push(Data(repeating: 2, count: 40))
        rewind.push(Data(repeating: 3, count: 40)) // Evicts first to stay <= 100 bytes
        XCTAssertEqual(rewind.count, 2)
        XCTAssertEqual(rewind.popLatest()?.first, 3)
        XCTAssertEqual(rewind.popLatest()?.first, 2)
        XCTAssertNil(rewind.popLatest())

        let fx = FrameExchange()
        let pixels: [UInt32] = [0xFFFF0000, 0xFF00FF00, 0xFF0000FF, 0xFFFFFFFF]
        pixels.withUnsafeBufferPointer { buf in
            fx.publish(source: buf.baseAddress!, width: 2, height: 2, aspectRatio: 1.0)
        }
        var consumedWidth = 0
        let seq1 = fx.consumeIfUpdated(lastSequence: 0) { _, w, _, _ in consumedWidth = w }
        XCTAssertGreaterThan(seq1, 0)
        XCTAssertEqual(consumedWidth, 2)

        // Second call with same sequence does not re-read
        consumedWidth = 0
        let seq2 = fx.consumeIfUpdated(lastSequence: seq1) { _, w, _, _ in consumedWidth = w }
        XCTAssertEqual(seq2, seq1)
        XCTAssertEqual(consumedWidth, 0)
    }

    func testCoreRegistryResolution() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("PixoraReg_\(UUID().uuidString)")
        let registry = CoreRegistry(paths: PixoraPaths(rootURL: tempDir))

        XCTAssertEqual(ConsoleSystem.allCases.count, 13)
        XCTAssertTrue(registry.hasAvailableCore(for: .nes))
        XCTAssertTrue(registry.hasAvailableCore(for: .gb))
        XCTAssertTrue(registry.hasAvailableCore(for: .gbc))
        XCTAssertTrue(registry.hasAvailableCore(for: .chip8))
        XCTAssertFalse(ConsoleSystem.gba.externalCoreCandidates.isEmpty)
        XCTAssertFalse(ConsoleSystem.snes.externalCoreCandidates.isEmpty)
        XCTAssertFalse(ConsoleSystem.n64.externalCoreCandidates.isEmpty)
        XCTAssertFalse(ConsoleSystem.nds.externalCoreCandidates.isEmpty)
        XCTAssertFalse(ConsoleSystem.ps1.externalCoreCandidates.isEmpty)
        XCTAssertFalse(ConsoleSystem.genesis.externalCoreCandidates.isEmpty)
        XCTAssertFalse(ConsoleSystem.pce.externalCoreCandidates.isEmpty)
    }
}
