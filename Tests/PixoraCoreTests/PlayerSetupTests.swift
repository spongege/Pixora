import XCTest
@testable import PixoraCore
import PixoraEmulation
import PixoraInput

final class PlayerSetupTests: XCTestCase {
    func testControllerSelectionSurvivesRestartAndSystemSwitch() throws {
        var profiles = ControllerProfiles()
        let base = ControllerButtonMapping()
        var snes = profiles.resolve(system: .snes, controller: "Pad", legacy: base)
        snes.bind(.shortcut(.quickSave), to: .l1)
        profiles.set(snes, system: .snes, controller: "Pad")
        var n64 = profiles.resolve(system: .n64, controller: "Pad", legacy: base)
        XCTAssertEqual(n64.binding(for: .faceX), .button(.cLeft))
        n64.bind(.shortcut(.fastForward), to: .l1)
        profiles.set(n64, system: .n64, controller: "Pad")
        let reopened = try JSONDecoder().decode(ControllerProfiles.self, from: JSONEncoder().encode(profiles))
        for system in [ConsoleSystem.snes, .n64, .snes] {
            XCTAssertEqual(reopened.resolve(system: system, controller: "Pad", legacy: base).binding(for: .l1),
                           .shortcut(system == .snes ? .quickSave : .fastForward))
        }
        XCTAssertEqual(reopened.resolve(system: .snes, controller: "Second Pad", legacy: base).binding(for: .l1), .button(.l))
        let legacyData = Data(#"{"slotToButton":{"faceX":11},"swapABXY":false}"#.utf8)
        let legacy = try JSONDecoder().decode(ControllerButtonMapping.self, from: legacyData)
        XCTAssertEqual(profiles.resolve(system: .n64, controller: "other", legacy: legacy).binding(for: .faceX), .button(.select))
    }

    func testLayoutInheritanceRotationAndBounds() throws {
        var layouts = TouchLayouts()
        let control = "button-4"
        let shared = TouchPlacement(x: 0.2, y: 0.7, scale: 1.2)
        let personal = TouchPlacement(x: 1, y: 1, scale: 1.5)
        layouts.set(shared, control: control, system: .gba, game: nil, landscape: false)
        layouts.set(personal, control: control, system: .gba, game: "game", landscape: false)
        var saved = try JSONDecoder().decode(TouchLayouts.self, from: JSONEncoder().encode(layouts))
        XCTAssertEqual(saved.resolved(system: .gba, game: "game", landscape: false)[control], personal)
        XCTAssertTrue(saved.resolved(system: .gba, game: "game", landscape: true).isEmpty)
        let bounds = CGRect(x: 0, y: 0, width: 390, height: 330)
        XCTAssertEqual(personal.frame(default: CGRect(x: 20,y: 32,width: 40,height: 40), in: bounds),
                       CGRect(x: 330, y: 270, width: 60, height: 60))
        saved.reset(system: .gba, game: "game", landscape: false)
        XCTAssertEqual(saved.resolved(system: .gba, game: "game", landscape: false)[control], shared)
    }

    func testExternalScreenRowsAndTouchMapMatchCorePixelCoordinates() throws {
        for gap in [0, 8, 32] {
            let height = 384 + gap
            let bottom = try XCTUnwrap(DSScreenSlice.bottom.rows(width: 256, height: height))
            XCTAssertEqual(DSScreenSlice.top.rows(width: 256, height: height), 0..<192)
            XCTAssertEqual(bottom, (192 + gap)..<height)
            for y in [0.0, 0.5, 1.0] {
                let encoded = DSScreenSlice.bottom.pointerY(unit: y, rows: bottom, height: height)
                let row = (Int(encoded) + 32768) * height / 65536
                XCTAssertEqual(row - bottom.lowerBound, min(191, Int(y * 192)))
            }
        }
        XCTAssertNil(DSScreenSlice.bottom.rows(width: 512, height: 192))
    }

    func testFirmwareRepairRejectsWrongFileAndPreservesInstalledCopy() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = PixoraPaths(rootURL: root)
        try paths.ensureDirectoriesExist()
        let game = GameEntry(title: "Disk", system: .nes, romRelativePath: "nes/game.fds", originalFileName: "game.fds",
                             sha256: String(repeating: "a", count: 64), fileSizeBytes: 1)
        try Data([0]).write(to: paths.romURL(for: game))
        XCTAssertEqual(GameReadiness.check(game, paths: paths), .diskFirmware)
        let source = root.appendingPathComponent("selected.rom")
        var synthetic = Data(repeating: 0, count: 8192)
        synthetic[8189] = 0xe0
        try synthetic.write(to: source)
        try GameReadiness.installDiskFirmware(from: source, paths: paths)
        XCTAssertEqual(GameReadiness.check(game, paths: paths), .ready)
        try Data([1]).write(to: source)
        XCTAssertThrowsError(try GameReadiness.installDiskFirmware(from: source, paths: paths))
        XCTAssertEqual(try Data(contentsOf: paths.biosDirectory.appendingPathComponent("disksys.rom")), synthetic)
    }

    func testRepairAndResumeUsingPackagedPlayStationCore() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let suite = env["PIXORA_TEST_DISC_SET"], let binary = env["PIXORA_TEST_PS1_CORE"] else {
            throw XCTSkip("Run against the extracted macOS release with the verified homebrew fixture.")
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = PixoraPaths(rootURL: root)
        let store = LibraryStore(paths: paths)
        let importer = ROMImporter(paths: paths, store: store)
        let saves = SaveManager(paths: paths)
        let source = URL(fileURLWithPath: suite)
        let result = await importer.importURLs([source.appendingPathComponent("test.m3u")])
        let game = try XCTUnwrap(result.singlePlayableGame)
        let entry = paths.romURL(for: game)
        let descriptor = CoreDescriptor(id: "pixora.core.pcsx_rearmed_libretro", displayName: "PS1", version: "test",
                                        supportedSystems: [.ps1], isBuiltIn: false, binaryURL: URL(fileURLWithPath: binary))
        func open() throws -> LibretroCore {
            let core = try LibretroCore(descriptor: descriptor, system: .ps1, paths: paths)
            try core.loadROM(url: entry, data: Data(contentsOf: entry))
            return core
        }
        let first = try open()
        for _ in 0..<180 { first.stepFrame(audioRing: nil) }
        let record = try await saves.saveState(game: game, slot: 1, coreID: first.coreID, rawState: first.saveState())
        first.shutdown()
        try FileManager.default.removeItem(at: entry.deletingLastPathComponent().appendingPathComponent("Disc 1/padtest.bin"))
        XCTAssertEqual(GameReadiness.check(game, paths: paths), .discFile("Disc 1/padtest.bin"))
        try await importer.repair(game, from: source)
        XCTAssertEqual(GameReadiness.check(game, paths: paths), .ready)
        let entries = await store.allGames()
        XCTAssertEqual(entries.map(\.id), [game.id])
        let reopened = try open()
        defer { reopened.shutdown() }
        let raw = try await saves.loadState(record: record, expectedGame: game, expectedCoreID: reopened.coreID)
        try reopened.loadState(raw)
        for _ in 0..<4 { reopened.stepFrame(audioRing: nil) }
        var visible = false
        reopened.withFramebuffer { p, w, h in
            visible = stride(from: 0, to: w*h, by: 7).contains { p[$0] != p[0] }
        }
        XCTAssertTrue(visible)
    }
}
