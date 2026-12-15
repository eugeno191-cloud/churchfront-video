import XCTest
@testable import CueVideo

/// Settings from the app's old name come over once, without replacing newer ones.
final class OldNameTests: XCTestCase {
    func testBringsSettingsOnce() {
        let d = UserDefaults(suiteName: "OldNameTests")!
        d.removePersistentDomain(forName: "OldNameTests")
        d.set("sources", forKey: "setupPage")
        OldName.bringSettings(to: d, from: ["preachingOn": true, "setupPage": "cameras", "NSWindow Frame x": "1"])
        XCTAssertTrue(d.bool(forKey: "preachingOn"))
        XCTAssertEqual(d.string(forKey: "setupPage"), "sources")
        XCTAssertNil(d.object(forKey: "NSWindow Frame x"))
        OldName.bringSettings(to: d, from: ["later": 1])
        XCTAssertNil(d.object(forKey: "later"))
    }
}
