import XCTest
import UIKit
import PixoraCore
@testable import Pixora

@MainActor
final class PhoneSetupTests: XCTestCase {
    func testEditedPadUsesMovedFrameForTouchAndLandscapePassthrough() {
        let pad = HandheldTouchCanvasView(frame: CGRect(x: 0, y: 0, width: 800, height: 370))
        pad.system = .nes
        pad.isLandscapeOverlay = true
        pad.layoutSubviews()
        let target = CGPoint(x: 400, y: 55)
        XCTAssertFalse(pad.point(inside: target, with: nil))
        pad.placements = ["button-\(RetroButton.a.rawValue)": TouchPlacement(x: 0.5, y: 55.0 / 370, scale: 1.4)]
        pad.layoutSubviews()
        XCTAssertTrue(pad.point(inside: target, with: nil))
        XCTAssertTrue(pad.digitalState(at: target).contains(.a))
        pad.placements = [:]
        pad.layoutSubviews()
        XCTAssertFalse(pad.digitalState(at: target).contains(.a))
    }

    func testExternalRoleAndSearchContinuationAreResolvable() throws {
        let manifest = try XCTUnwrap(Bundle.main.infoDictionary?["UIApplicationSceneManifest"] as? [String: Any])
        let configs = try XCTUnwrap(manifest["UISceneConfigurations"] as? [String: Any])
        let roles = try XCTUnwrap(configs["UIWindowSceneSessionRoleExternalDisplayNonInteractive"] as? [[String: Any]])
        let name = try XCTUnwrap(roles.first?["UISceneDelegateClassName"] as? String)
        XCTAssertTrue(NSClassFromString(name) is ExternalSceneDelegate.Type)
        let game = GameEntry(title: "Original", system: .gb, romRelativePath: "gb/g.gb", originalFileName: "g.gb",
                             sha256: String(repeating: "b", count: 64), fileSizeBytes: 40)
        let id = try XCTUnwrap(GameLaunchLink.url(for: game)).absoluteString
        var renamed = game
        renamed.title = "Renamed"
        let item = LibrarySearchIndex.item(for: renamed, id: id)
        XCTAssertEqual(item.attributeSet.title, "Renamed")
        XCTAssertEqual(GameLaunchLink.digest(from: try XCTUnwrap(URL(string: item.uniqueIdentifier))), game.sha256)
    }
}
