import XCTest
@testable import PixoraCore

final class CollectionTests: XCTestCase {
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
