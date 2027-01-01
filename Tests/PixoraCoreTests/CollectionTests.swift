import XCTest
@testable import PixoraCore

final class CollectionTests: XCTestCase {
    @MainActor
    func testSkinPreferencesSurviveRotationRestartAndMissingImports() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("midnightStealth", forKey: "pixora.controllerSkinTheme")
        defaults.set("old", forKey: "pixora.activeCustomSkinID")
        let skins = [CustomSkinDescriptor(id: "old", name: "Global"),
                     CustomSkinDescriptor(id: "nes", name: "Console", systemRawValue: "nes")]
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.resolvedSkin(for: .nes, display: .portrait, installed: skins).custom?.id, "old")
        settings.setSkinChoice(.custom("nes"), for: .nes, display: .portrait)
        settings.setSkinChoice(.builtIn(.nightAtlas), for: .nes, display: .landscape)
        settings.setSkinChoice(.custom("nes"), for: .gb, display: .desktop)
        let saved = AppSettings(defaults: defaults)
        XCTAssertEqual(saved.resolvedSkin(for: .nes, display: .portrait, installed: skins).custom?.id, "nes")
        XCTAssertEqual(saved.resolvedSkin(for: .nes, display: .portrait, installed: [skins[0]]).custom?.id, "old")
        XCTAssertEqual(saved.resolvedSkin(for: .gb, display: .desktop, installed: skins).custom?.id, "old")
        let landscape = saved.resolvedSkin(for: .nes, display: .landscape, installed: skins)
        XCTAssertEqual(landscape.theme, .nightAtlas)
        XCTAssertNil(landscape.custom)
        saved.setSkinChoice(nil, for: .nes, display: .landscape)
        XCTAssertEqual(saved.resolvedSkin(for: .nes, display: .landscape, installed: []).theme, .midnightStealth)
    }

    func testShippedAtlasAndEditionIndex() throws {
        XCTAssertEqual(Set(AtlasSkin.collection.keys), Set(ConsoleSystem.allCases.map(\.rawValue)))
        for system in ConsoleSystem.allCases {
            let bytes = try Data(contentsOf: XCTUnwrap(AtlasSkin.imageURL(for: system)))
            XCTAssertTrue(bytes.starts(with: [137, 80, 78, 71]))
        }
        let fingerprint = "33D23C2F2CFA4C9EFEC87F7BC1321CE3CE6C89BD"
        let edition = try XCTUnwrap(ROMCatalog.edition(system: .nes, fingerprint: fingerprint))
        XCTAssertEqual(edition.name, "Super Mario Bros. (World)")
        XCTAssertFalse(ROMCatalog.cheats(for: edition).isEmpty)
        XCTAssertEqual(ROMCatalog.cheatCount(for: edition), ROMCatalog.cheats(for: edition).count)
        XCTAssertNil(ROMCatalog.edition(system: .gb, fingerprint: fingerprint))
    }

    func testPresetIsOptInIdempotentAndPersistent() async throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let paths = PixoraPaths(rootURL: temp)
        let store = CheatStore(paths: paths)
        let edition = try XCTUnwrap(ROMCatalog.edition(system: .nes, fingerprint: "33D23C2F2CFA4C9EFEC87F7BC1321CE3CE6C89BD"))
        let preset = try XCTUnwrap(ROMCatalog.cheats(for: edition).first)
        let game = UUID()
        let initial = await store.enabledCheats(for: game)
        XCTAssertTrue(initial.isEmpty)
        let first = try await store.setPreset(preset, enabled: true, for: game)
        let again = try await store.setPreset(preset, enabled: true, for: game)
        XCTAssertEqual(first.map(\.id), again.map(\.id))
        let reopened = CheatStore(paths: paths)
        let enabled = await reopened.enabledCheats(for: game)
        XCTAssertEqual(enabled.map(\.code), [preset.code])
        _ = try await reopened.add(gameID: game, name: "Older manual code", code: preset.code.lowercased(), format: preset.format)
        _ = try await reopened.setPreset(preset, enabled: false, for: game)
        let disabled = await store.enabledCheats(for: game)
        XCTAssertTrue(disabled.isEmpty)
    }

    func testFolderImportReportsPlayableFilesAndCanBeRepeated() async throws {
        actor Report {
            var names: [String] = []
            func add(_ name: String) { names.append(name) }
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Drop/Nested")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data([0x12, 0]).write(to: folder.appendingPathComponent("Loop.ch8"))
        try Data([0]).write(to: folder.appendingPathComponent("notes.txt"))
        let paths = PixoraPaths(rootURL: root.appendingPathComponent("Library"))
        let importer = ROMImporter(paths: paths, store: LibraryStore(paths: paths))
        let report = Report()
        let summary = await importer.importURLs([folder.deletingLastPathComponent()]) { await report.add($0) }
        let names = await report.names
        XCTAssertEqual(names, ["Loop.ch8"])
        XCTAssertEqual(summary.singlePlayableGame?.system, .chip8)
        let again = await importer.importURLs([folder])
        XCTAssertEqual(again.duplicates.first?.id, summary.imported.first?.id)
    }

    func testRenamedUnmatchedCartridgeDoesNotGetAnotherGamesCodes() async throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let paths = PixoraPaths(rootURL: temp)
        let importer = ROMImporter(paths: paths, store: LibraryStore(paths: paths))
        let result = try await importer.importData(Data(repeating: 0, count: 32768), fileName: "Tetris (World).gb")
        XCTAssertEqual(result.entry.title, "Tetris")
        XCTAssertNil(result.entry.catalogFingerprint)
        XCTAssertNil(ROMCatalog.edition(for: result.entry, paths: paths))
    }
}
