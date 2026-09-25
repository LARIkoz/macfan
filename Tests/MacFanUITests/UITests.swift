import XCTest
@testable import MacFanSMC
@testable import MacFanUI

// Tests for the REAL menu-bar control code (FanModel), the same methods
// the menu buttons call. Privileged actions are not triggered here;
// the osascript mechanism behind them was verified live separately.

final class FanModelTests: XCTestCase {
    let testLabel = "local.macfan.bar.test"

    override func tearDown() {
        let plist = loginItemPlist(label: testLabel)
        if FileManager.default.fileExists(atPath: plist.path) {
            _ = runShell("launchctl bootout gui/$(id -u)/\(testLabel) 2>/dev/null")
            try? FileManager.default.removeItem(at: plist)
        }
        super.tearDown()
    }

    @MainActor
    func testRefreshReadsLiveTemp() {
        let m = FanModel()
        m.refresh()
        XCTAssertNotEqual(m.menuTitle, "--", "menubar title must show hottest CPU temp")
        XCTAssertTrue(m.statusLine.contains("C "), "status line must carry temp: \(m.statusLine)")
        XCTAssertTrue(m.statusLine.contains("rpm") || m.statusLine.contains("no fans"))
    }

    @MainActor
    func testLoginToggleRoundtrip() {
        let m = FanModel()
        let plist = loginItemPlist(label: testLabel)
        XCTAssertFalse(FileManager.default.fileExists(atPath: plist.path))
        m.toggleLoginItem(label: testLabel, target: "/bin/true")
        XCTAssertTrue(FileManager.default.fileExists(atPath: plist.path), "toggle ON must write plist")
        XCTAssertEqual(m.lastError, "")
        let body = (try? String(contentsOf: plist, encoding: .utf8)) ?? ""
        XCTAssertTrue(body.contains(testLabel))
        XCTAssertTrue(body.contains("/bin/true"))
        m.toggleLoginItem(label: testLabel, target: "/bin/true")
        XCTAssertFalse(FileManager.default.fileExists(atPath: plist.path), "toggle OFF must remove plist")
    }

    @MainActor
    func testSettingsPersist() {
        let m = FanModel()
        m.trigger = 85
        m.releaseTemp = 55
        m.boostMinutes = 3
        m.boostRPMText = "4000"
        let d = UserDefaults.standard
        XCTAssertEqual(d.double(forKey: "trigger"), 85)
        XCTAssertEqual(d.double(forKey: "releaseTemp"), 55)
        XCTAssertEqual(d.double(forKey: "boostMinutes"), 3)
        XCTAssertEqual(d.string(forKey: "boostRPMText"), "4000")
        d.removeObject(forKey: "trigger")
        d.removeObject(forKey: "releaseTemp")
        d.removeObject(forKey: "boostMinutes")
        d.removeObject(forKey: "boostRPMText")
    }

    func testAppleScriptQuoting() {
        XCTAssertEqual(appleScriptQuote("a'b\"c\\d"), "\"a'b\\\"c\\\\d\"")
    }
}
