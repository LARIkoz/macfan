import XCTest
@testable import MacFanSMC

final class CodecTests: XCTestCase {
    func testSP78() {
        XCTAssertEqual(decodeSP78([0x50, 0x80])!, 80.5, accuracy: 0.001)
        XCTAssertEqual(decodeSP78([0x3C, 0x00])!, 60.0, accuracy: 0.001)
        XCTAssertEqual(decodeSP78([0xFF, 0x00])!, -1.0, accuracy: 0.001)
        XCTAssertNil(decodeSP78([0x10]))
    }

    func testFPE2() {
        XCTAssertEqual(decodeFPE2([0x1F, 0x40])!, 2000.0, accuracy: 0.001)
        XCTAssertEqual(encodeFPE2(2000), [0x1F, 0x40])
        XCTAssertNil(decodeFPE2([0x10]))
    }

    func testFLTRoundtrip() {
        for v in [0.0, 1200.0, 2500.5, 6500.0] {
            XCTAssertEqual(decodeFLT(encodeFLT(v))!, v, accuracy: 0.01)
        }
        XCTAssertNil(decodeFLT([0, 0, 0]))
    }

    func testRPMDispatch() {
        XCTAssertNotNil(decodeRPM(bytes: encodeFLT(2000), type: "flt "))
        XCTAssertNotNil(decodeRPM(bytes: encodeFPE2(2000), type: "fpe2"))
        XCTAssertNil(decodeRPM(bytes: [0, 0], type: "ui16"))
        XCTAssertNotNil(encodeRPM(2000, type: "flt "))
        XCTAssertNil(encodeRPM(2000, type: "sp78"))
    }

    func testTempDispatch() {
        XCTAssertEqual(decodeTemp(bytes: [0x50, 0x00], type: "sp78")!, 80.0, accuracy: 0.001)
        XCTAssertEqual(decodeTemp(bytes: encodeFLT(72.5), type: "flt ")!, 72.5, accuracy: 0.01)
        XCTAssertNil(decodeTemp(bytes: [0, 0], type: "ui16"))
    }

    func testPlausibleWindow() {
        XCTAssertFalse(isPlausibleTemp(5.0))
        XCTAssertTrue(isPlausibleTemp(36.6))
        XCTAssertTrue(isPlausibleTemp(80.0))
        XCTAssertFalse(isPlausibleTemp(125.0))
    }

    func testFourCCRoundtrip() throws {
        XCTAssertEqual(smcFourCCString(try smcFourCC("F0Tg")), "F0Tg")
        XCTAssertThrowsError(try smcFourCC("TOOLONG"))
    }
}

final class BoostEngineTests: XCTestCase {
    let cfg = BoostConfig(triggerC: 80, releaseC: 60, maxBoostSeconds: 120, pollSeconds: 1)

    func testIdleBelowTrigger() {
        let t = boostNext(tempC: 79.9, now: Date(), phase: .idle, config: cfg)
        XCTAssertEqual(t.action, .none)
        XCTAssertEqual(t.phase, .idle)
    }

    func testIdleAtTriggerStarts() {
        let now = Date()
        let t = boostNext(tempC: 80.0, now: now, phase: .idle, config: cfg)
        XCTAssertEqual(t.action, .startBoost)
        XCTAssertEqual(t.phase, .boosting(since: now))
    }

    func testBoostingHoldsBetween() {
        let since = Date().addingTimeInterval(-30)
        let t = boostNext(tempC: 70, now: Date(), phase: .boosting(since: since), config: cfg)
        XCTAssertEqual(t.action, .keepBoost)
    }

    func testBoostingStopsAtRelease() {
        let since = Date().addingTimeInterval(-30)
        let t = boostNext(tempC: 60.0, now: Date(), phase: .boosting(since: since), config: cfg)
        if case .stopBoost(let r) = t.action {
            XCTAssertTrue(r.contains("60.0"))
        } else { XCTFail("expected stopBoost, got \(t.action)") }
        XCTAssertEqual(t.phase, .idle)
    }

    func testBoostingStopsOnTimeout() {
        let since = Date().addingTimeInterval(-121)
        let t = boostNext(tempC: 95, now: Date(), phase: .boosting(since: since), config: cfg)
        if case .stopBoost(let r) = t.action {
            XCTAssertTrue(r.contains("120"))
        } else { XCTFail("expected timeout stopBoost, got \(t.action)") }
        XCTAssertEqual(t.phase, .idle)
    }

    func testNilTempNeverStarts() {
        let t = boostNext(tempC: nil, now: Date(), phase: .idle, config: cfg)
        XCTAssertEqual(t.action, .none)
    }

    func testNilTempNeverStops() {
        let since = Date()
        let t = boostNext(tempC: nil, now: since.addingTimeInterval(5), phase: .boosting(since: since), config: cfg)
        XCTAssertEqual(t.action, .keepBoost)
    }

    func testConfigValidation() {
        XCTAssertThrowsError(try BoostConfig(triggerC: 60, releaseC: 60).validated())
        XCTAssertThrowsError(try BoostConfig(triggerC: 60, releaseC: 70).validated())
        XCTAssertThrowsError(try BoostConfig(maxBoostSeconds: 0).validated())
        XCTAssertNoThrow(try BoostConfig().validated())
    }
}

final class HardwareLogicTests: XCTestCase {
    func testModeKeyProbeOrder() {
        XCTAssertEqual(modeKeyCandidates(0), ["F0md", "F0Md"])
    }

    func testHottest() {
        XCTAssertNil(hottestCPU([]))
        let rs = [TempReading(key: "a", label: "a", celsius: 50),
                  TempReading(key: "b", label: "b", celsius: 77.5)]
        XCTAssertEqual(hottestCPU(rs)?.key, "b")
    }

    func testClamp() {
        let f = FanStatus(index: 0, mode: "auto", actualRPM: 2000, targetRPM: 2000,
                          minRPM: 1000, maxRPM: 6000, modeKey: "F0md")
        XCTAssertEqual(clampRPM(99999, fan: f), 6000)
        XCTAssertEqual(clampRPM(-5, fan: f), 1000)
        XCTAssertEqual(clampRPM(3000, fan: f), 3000)
    }

    func testCatalogForM1Max() {
        let keys = SensorCatalog.cpuKeys(forModel: "MacBookPro18,2").map(\.key)
        XCTAssertTrue(keys.contains("Tp01"))
        XCTAssertTrue(keys.contains("TC0P"))
    }
}

final class LiveSMCTests: XCTestCase {
    func testSMCReadsOnThisMac() throws {
        guard let smc = try? SMCConnection() else {
            throw XCTSkip("no AppleSMC service (VM?)")
        }
        let fans = readFans(smc)
        XCTAssertFalse(fans.isEmpty, "M1 Max MacBook Pro must expose fans")
        let cpu = try readCPUTemps(smc)
        XCTAssertFalse(cpu.isEmpty, "must read at least one CPU temp")
        XCTAssertNotNil(hottestCPU(cpu))
    }

    /// Guarded write test: only with root + MACFAN_ALLOW_WRITE=1.
    /// Pins fans slightly above minimum for ~4s, then restores auto.
    func testFanWriteRoundtrip() throws {
        guard ProcessInfo.processInfo.environment["MACFAN_ALLOW_WRITE"] == "1" else {
            throw XCTSkip("set MACFAN_ALLOW_WRITE=1 to run the write test")
        }
        guard getuid() == 0 else {
            throw XCTSkip("write test needs root")
        }
        let smc = try SMCConnection()
        let fans = readFans(smc)
        guard let f0 = fans.first, f0.maxRPM > 0 else {
            throw XCTSkip("no usable fan data")
        }
        let target = Double(min(f0.minRPM + 300, f0.maxRPM))
        _ = try boostFans(smc, rpm: target)
        Thread.sleep(forTimeInterval: 4)
        let mid = readFans(smc)
        XCTAssertEqual(mid.first?.mode, "forced")
        _ = try restoreAuto(smc)
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(readFans(smc).first?.mode, "auto")
    }
}
