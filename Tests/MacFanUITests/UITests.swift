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
    func testStockTrigger80MigratesOnce() {
        let d = UserDefaults.standard
        d.set(false, forKey: "triggerPolicy70")
        d.set(80.0, forKey: "trigger")
        let migrated = FanModel()
        XCTAssertEqual(migrated.trigger, 70)
        XCTAssertEqual(migrated.triggerText, "70")
        XCTAssertTrue(d.bool(forKey: "triggerPolicy70"))
        d.set(false, forKey: "triggerPolicy70")
        d.set(75.0, forKey: "trigger")
        let custom = FanModel()
        XCTAssertEqual(custom.trigger, 75, "a trigger the user set must survive the one-time move")
        d.removeObject(forKey: "trigger")
        d.removeObject(forKey: "triggerPolicy70")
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

    func testTrimNum() {
        XCTAssertEqual(trimNum(80), "80")
        XCTAssertEqual(trimNum(47.5), "47.5")
        XCTAssertEqual(trimNum(2.0), "2")
    }

    @MainActor
    func testCommitSettings() {
        let m = FanModel()
        m.triggerText = "85"
        m.releaseText = "55"
        m.minutesText = "3"
        m.rpmText = "4000"
        m.commitSettings()
        XCTAssertEqual(m.trigger, 85)
        XCTAssertEqual(m.releaseTemp, 55)
        XCTAssertEqual(m.boostMinutes, 3)
        XCTAssertEqual(m.boostRPMText, "4000")
        m.triggerText = "junk"
        m.commitSettings()
        XCTAssertEqual(m.trigger, 85, "invalid input must keep last good value")
        XCTAssertEqual(m.triggerText, "85", "field must snap back to stored value")
        let d = UserDefaults.standard
        d.removeObject(forKey: "trigger")
        d.removeObject(forKey: "releaseTemp")
        d.removeObject(forKey: "boostMinutes")
        d.removeObject(forKey: "boostRPMText")
    }

    @MainActor
    func testRefreshSetsPill() {
        let m = FanModel()
        m.refresh()
        XCTAssertTrue(["● BOOSTING", "○ Auto · watching", "○ Manual"].contains(m.pill), "unexpected pill: \(m.pill)")
    }

    func testAppleScriptQuoting() {
        XCTAssertEqual(appleScriptQuote("a'b\"c\\d"), "\"a'b\\\"c\\\\d\"")
    }

    func testDaemonPlistBody() {
        let body = daemonPlistBody(trigger: 80, release: 60, minutes: 2, rpm: "max")
        XCTAssertTrue(body.contains(daemonLabel))
        XCTAssertTrue(body.contains(daemonBinPath))
        XCTAssertTrue(body.contains("<string>daemon</string>"))
        XCTAssertTrue(body.contains("<string>80.0</string>"))
        XCTAssertTrue(body.contains("<string>60.0</string>"))
        XCTAssertTrue(body.contains("<string>2.0</string>"))
        XCTAssertTrue(body.contains("<string>max</string>"))
        XCTAssertTrue(body.contains("<key>KeepAlive</key>"))
        XCTAssertFalse(body.contains("'"), "plist must not contain single quotes (printf quoting)")
    }

    func testDaemonScripts() {
        let inst = daemonInstallScript(sourceBinary: "/tmp/macfan", trigger: 80, release: 60, minutes: 2, rpm: "max")
        XCTAssertTrue(inst.contains("[ '/tmp/macfan' -ef \(daemonBinPath) ] || (rm -f \(daemonBinPath) && cp '/tmp/macfan' \(daemonBinPath))"))
        XCTAssertTrue(inst.contains("bootstrap system \(daemonPlistPath)"))
        XCTAssertTrue(inst.hasPrefix("launchctl bootout system/\(daemonLabel)"), "stop daemon before touching its binary")
        let setup = daemonSetupScript(user: "tester", trigger: 80, release: 60, minutes: 2, rpm: "max")
        XCTAssertTrue(setup.hasPrefix("launchctl bootout system/\(daemonLabel)"))
        XCTAssertTrue(setup.contains("rm -f \(daemonBinPath) && cp"))
        let rem = daemonRemoveScript()
        XCTAssertTrue(rem.contains("bootout system/\(daemonLabel)"))
        XCTAssertTrue(rem.contains("rm -f \(daemonPlistPath)"))
        XCTAssertTrue(rem.contains("'\(daemonBinPath)' auto"))
    }

    func testManualChannelRoundtrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let reqP = dir.appendingPathComponent("req.json").path
        let resP = dir.appendingPathComponent("res.json").path
        let req = ManualRequest(action: "boost", rpm: "max", seconds: 30)
        try writeManualRequest(req, path: reqP)
        let back = readManualRequest(path: reqP)
        XCTAssertEqual(back?.id, req.id)
        XCTAssertEqual(back?.rpm, "max")
        try writeManualResult(ManualResult(id: req.id, ok: true, detail: "ok"), path: resP)
        let res = readManualResult(path: resP)
        XCTAssertEqual(res?.id, req.id)
        XCTAssertTrue(res?.ok ?? false)
        try? FileManager.default.removeItem(at: dir)
    }

    func testManualChannelTimeout() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let reqP = dir.appendingPathComponent("req.json").path
        let resP = dir.appendingPathComponent("res.json").path
        XCTAssertThrowsError(try sendManualRequest(action: "boost", rpm: "max", seconds: 5, timeout: 0.3, requestPath: reqP, resultPath: resP))
        try? FileManager.default.removeItem(at: dir)
    }

    func testClaimDeletesRequest() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let reqP = dir.appendingPathComponent("req.json").path
        let req = ManualRequest(action: "boost", rpm: "max", seconds: 5)
        try writeManualRequest(req, path: reqP)
        XCTAssertEqual(claimManualRequest(path: reqP)?.id, req.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: reqP), "claimed request must be deleted")
        XCTAssertNil(claimManualRequest(path: reqP), "second claim must find nothing")
        try? FileManager.default.removeItem(at: dir)
    }

    func testResolveRPM() {
        XCTAssertEqual(resolveRPM("max", maxima: [5348, 5776]), 5776)
        XCTAssertEqual(resolveRPM("2500", maxima: [5348]), 2500)
        XCTAssertNil(resolveRPM("fast", maxima: [5348]))
        XCTAssertEqual(resolveRPM("max", maxima: []), 0)
    }

    func testSudoersLine() {
        let line = sudoersLine(user: "tester")
        XCTAssertTrue(line.hasPrefix("tester ALL=(ALL) NOPASSWD: "))
        XCTAssertTrue(line.contains(daemonBinPath))
        XCTAssertTrue(line.contains("bootstrap system \(daemonPlistPath)"))
        XCTAssertTrue(line.contains("bootout system/\(daemonLabel)"))
        XCTAssertFalse(line.contains("'"), "sudoers line must be single-quote free")
    }

    func testSetupScript() {
        let s = daemonSetupScript(user: "tester", trigger: 80, release: 60, minutes: 2, rpm: "max")
        XCTAssertTrue(s.contains("cp '\(stagedBinaryPath)' \(daemonBinPath)"))
        XCTAssertTrue(s.contains("visudo -c -f /tmp/sudoers-check"))
        XCTAssertTrue(s.contains("cp /tmp/sudoers-check \(sudoersPath)"))
        XCTAssertTrue(s.contains(daemonPlistBody(trigger: 80, release: 60, minutes: 2, rpm: "max").prefix(60)))
        XCTAssertFalse(s.contains("&& launchctl bootstrap") || s.contains("; launchctl bootstrap"),
                         "bootstrap must not execute in osascript context")
    }

    func testDaemonNotRunningWhenAbsent() throws {
        if FileManager.default.fileExists(atPath: daemonPlistPath) {
            throw XCTSkip("daemon plist installed on this machine")
        }
        XCTAssertFalse(daemonIsRunning())
    }
}
