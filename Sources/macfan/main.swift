import Foundation
import MacFanSMC
import MacFanUI

// macfan: status/temps/dump monitoring plus privileged boost/auto/daemon.
// Exit codes: 0 ok, 1 runtime error, 2 needs root, 64 usage error.

func printErr(_ s: String) {
    FileHandle.standardError.write(Data((s + "\n").utf8))
}

func jsonPrint<T: Encodable>(_ v: T) {
    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys, .prettyPrinted]
    if let d = try? enc.encode(v), let s = String(data: d, encoding: .utf8) {
        print(s)
    }
}

func usage() -> Never {
    printErr("""
    usage: macfan <command> [options]
      status [--json]                 fan RPMs and mode (no root needed)
      temps [--json]                  CPU/GPU temps + hottest (no root needed)
      dump [--all] [--json]           probe SMC keys: fans, Ftst, temps
      doctor                          environment report + verdicts
      boost --rpm N [--fan I] [--seconds S] [--json]   force RPM (root)
      max [--fan I] [--seconds S] [--json]             force max RPM (root)
      auto [--fan I] [--json]         restore macOS control (root)
      daemon [--trigger 70] [--release 60] [--minutes 2] [--rpm max|N]
             [--interval 1] [--json-log] [--once]      auto-boost loop (root for writes)
      install-daemon [same daemon options]            install LaunchDaemon (root)
      uninstall-daemon                                remove LaunchDaemon (root)
      manual --rpm max|N --seconds S                   one manual boost via daemon (no root)
    """)
    exit(64)
}

struct Opts {
    var flags: Set<String> = []
    var values: [String: String] = [:]
    var positionals: [String] = []
}

func parseOpts(_ args: [String]) -> Opts {
    var o = Opts()
    var i = 0
    while i < args.count {
        let a = args[i]
        if a.hasPrefix("--") {
            let k = String(a.dropFirst(2))
            if i + 1 < args.count, !args[i + 1].hasPrefix("--") {
                o.values[k] = args[i + 1]; i += 2
            } else {
                o.flags.insert(k); i += 1
            }
        } else if a.hasPrefix("-"), a.count == 2 {
            o.flags.insert(String(a.dropFirst())); i += 1
        } else {
            o.positionals.append(a); i += 1
        }
    }
    return o
}

func openSMC() -> SMCConnection {
    do { return try SMCConnection() }
    catch { printErr("macfan: cannot open SMC: \(error)"); exit(1) }
}

func fail(_ msg: String, code: Int32 = 1) -> Never {
    printErr("macfan: \(msg)")
    exit(code)
}

func fanTable(_ fans: [FanStatus]) {
    print("fan  mode     actual  target     min     max  modekey")
    for f in fans {
        let mode = f.mode.padding(toLength: 7, withPad: " ", startingAt: 0)
        print(String(format: "%-4d %@ %6d %7d %7d %7d  %@", f.index, mode, f.actualRPM, f.targetRPM, f.minRPM, f.maxRPM, f.modeKey ?? "-"))
    }
}

func tempTable(cpu: [TempReading], gpu: [TempReading]) {
    for t in cpu {
        print(String(format: "CPU %-14@ %@  %.1fC", t.key, t.label.padding(toLength: 14, withPad: " ", startingAt: 0), t.celsius))
    }
    for t in gpu {
        print(String(format: "GPU %-14@ %@  %.1fC", t.key, t.label.padding(toLength: 14, withPad: " ", startingAt: 0), t.celsius))
    }
    if let h = hottestCPU(cpu) {
        print(String(format: "hottest: %@ %@ %.1fC", h.key, h.label, h.celsius))
    } else {
        print("hottest: no CPU readings")
    }
}

// MARK: - Daemon

func macfanSignalHandler(_ sig: Int32) {
    emergencyRestoreAuto()
    Darwin._exit(128 + sig)
}

struct DaemonLog: Encodable {
    let ts: String
    let hottestC: Double?
    let hottestKey: String?
    let phase: String
    let action: String
    let fanRPM: [Int]
    enum CodingKeys: String, CodingKey {
        case ts
        case hottestC = "hottest_c"
        case hottestKey = "hottest_key"
        case phase, action
        case fanRPM = "fan_rpm"
    }
}

/// Keep the LaunchDaemon plist aligned with the live menu file so a reboot
/// does not revive the previous trigger. launchd keeps the running process;
/// this write does not restart it.
func persistDaemonPolicy(_ config: BoostConfig, rpmText: String) {
    let body = daemonPlistBody(trigger: config.triggerC, release: config.releaseC,
                               minutes: config.maxBoostSeconds / 60, rpm: rpmText)
    let url = URL(fileURLWithPath: daemonPlistPath)
    if (try? String(contentsOf: url, encoding: .utf8)) == body { return }
    try? body.write(to: url, atomically: true, encoding: .utf8)
}

func runDaemon(_ o: Opts) {
    let trigger = Double(o.values["trigger"] ?? "70") ?? 70
    let release = Double(o.values["release"] ?? "60") ?? 60
    let minutes = Double(o.values["minutes"] ?? "2") ?? 2
    let interval = Double(o.values["interval"] ?? "1") ?? 1
    let jsonLog = o.flags.contains("json-log")
    let once = o.flags.contains("once")
    let rpmOpt = o.values["rpm"] ?? "max"
    let boostRPM: Double? = rpmOpt == "max" ? nil : Double(rpmOpt)
    if o.values["rpm"] != nil, rpmOpt != "max", boostRPM == nil {
        fail("--rpm must be 'max' or a number")
    }
    var config: BoostConfig
    do {
        config = try BoostConfig(triggerC: trigger, releaseC: release,
                                 maxBoostSeconds: minutes * 60, pollSeconds: interval,
                                 boostRPM: boostRPM).validated()
    } catch {
        fail("bad config: \(error)", code: 64)
    }
    var rpmText = rpmOpt

    signal(SIGINT, macfanSignalHandler)
    signal(SIGTERM, macfanSignalHandler)
    let smc = openSMC()
    var fans = readFans(smc)
    if fans.isEmpty { fail("no fans found on this machine") }
    let canWrite = getuid() == 0
    if !canWrite {
        printErr("macfan: not root, running monitor-only (no fan writes)")
    }
    let df = ISO8601DateFormatter()
    df.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var phase = BoostPhase.idle
    var keepalive = 0
    var boostTarget: Double = boostRPM ?? Double(fans.map(\.maxRPM).max() ?? 0)
    var lastBadAutoConfig = false
    var lastManualID: String?
    var manualUntil: Date?
    var manualRPM = boostTarget
    var manualPercent: Int?
    var manualKeepalive = 0
    var policyOn = true

    if !jsonLog {
        print("macfan daemon: trigger=\(trigger)C release=\(release)C hold-until-release sensor-cap=\(minutes)min rpm=\(rpmOpt) interval=\(interval)s")
    }
    while true {
        if let file = readAutoConfig() {
            if let next = boostConfig(from: file, pollSeconds: config.pollSeconds) {
                lastBadAutoConfig = false
                if next.triggerC != config.triggerC || next.releaseC != config.releaseC
                    || next.maxBoostSeconds != config.maxBoostSeconds || next.boostRPM != config.boostRPM {
                    config = next
                    rpmText = file.rpm
                    boostTarget = next.boostRPM ?? Double(fans.map(\.maxRPM).max() ?? 0)
                    if canWrite { persistDaemonPolicy(config, rpmText: rpmText) }
                    if !jsonLog {
                        print("macfan config: trigger=\(config.triggerC)C release=\(config.releaseC)C hold-until-release sensor-cap=\(config.maxBoostSeconds / 60)min rpm=\(rpmText)")
                        fflush(stdout)
                    }
                }
            } else if !lastBadAutoConfig {
                lastBadAutoConfig = true
                printErr("macfan: ignoring auto config, release must be below trigger")
            }
        }
        let cpu = (try? readCPUTemps(smc)) ?? []
        let hot = hottestCPU(cpu)
        fans = readFans(smc)
        let now = Date()
        if let req = claimManualRequest(), req.id != lastManualID {
            lastManualID = req.id
            if req.action == "boost" {
                // seconds <= 0 holds until Fans auto or another power pick.
                // A positive duration is the timed "Boost now" path.
                manualUntil = req.seconds <= 0 ? .distantFuture : now.addingTimeInterval(req.seconds)
                manualKeepalive = 0
                manualPercent = powerPercent(in: req.rpm)
                if manualPercent == nil {
                    manualRPM = resolveRPM(req.rpm, maxima: fans.map(\.maxRPM)) ?? boostTarget
                }
                if canWrite {
                    do {
                        if let pct = manualPercent {
                            _ = try boostFans(smc, rpm: 0, powerPercent: pct)
                            try? writeManualResult(ManualResult(id: req.id, ok: true, detail: "holding \(pct)%"))
                        } else {
                            _ = try boostFans(smc, rpm: manualRPM)
                            try? writeManualResult(ManualResult(id: req.id, ok: true, detail: "boosting \(Int(manualRPM))rpm for \(Int(req.seconds))s"))
                        }
                    } catch {
                        manualUntil = nil
                        manualPercent = nil
                        try? writeManualResult(ManualResult(id: req.id, ok: false, detail: "\(error)"))
                    }
                } else {
                    manualUntil = nil
                    manualPercent = nil
                    try? writeManualResult(ManualResult(id: req.id, ok: false, detail: "daemon has no root, cannot write fans"))
                }
            } else if req.action == "auto" {
                manualUntil = nil
                manualPercent = nil
                if canWrite {
                    do {
                        _ = try restoreAuto(smc)
                        try? writeManualResult(ManualResult(id: req.id, ok: true, detail: "auto"))
                    } catch {
                        try? writeManualResult(ManualResult(id: req.id, ok: false, detail: "\(error)"))
                    }
                } else {
                    try? writeManualResult(ManualResult(id: req.id, ok: false, detail: "daemon has no root, cannot write fans"))
                }
            } else {
                try? writeManualResult(ManualResult(id: req.id, ok: false, detail: "unknown action \(req.action)"))
            }
            fans = readFans(smc)
        }
        var manualHold = false
        if let until = manualUntil {
            if now >= until {
                manualUntil = nil
                if canWrite { _ = try? restoreAuto(smc) }
            } else {
                manualHold = true
                manualKeepalive += 1
                if canWrite, manualKeepalive >= 5 {
                    manualKeepalive = 0
                    if let pct = manualPercent {
                        _ = try? boostFans(smc, rpm: 0, powerPercent: pct)
                    } else {
                        _ = try? boostFans(smc, rpm: manualRPM)
                    }
                }
            }
        }
        let enabled = readAutoPolicy()
        if enabled != policyOn {
            policyOn = enabled
            if !jsonLog {
                print("macfan policy: auto-boost \(enabled ? "on" : "off")")
                fflush(stdout)
            }
        }
        // Pausing the temperature rule releases an automatic boost only.
        // A power hold (manualUntil) keeps its RPM.
        if !enabled && !manualHold && phase != .idle {
            if canWrite { _ = try? restoreAuto(smc) }
            phase = .idle
        }
        let tick = (manualHold || !enabled) ? BoostTick(phase: manualHold ? phase : .idle, action: .none)
            : boostNext(tempC: hot?.celsius, now: now, phase: phase, config: config)
        phase = tick.phase
        var actionName = manualHold ? "manual" : "none"
        switch tick.action {
        case .none:
            break
        case .startBoost:
            actionName = "startBoost"
            if canWrite {
                do {
                    _ = try boostFans(smc, rpm: boostTarget)
                    keepalive = 0
                } catch {
                    printErr("macfan: boost failed: \(error)")
                    actionName = "startBoost FAILED"
                }
            }
        case .keepBoost:
            keepalive += 1
            if canWrite, keepalive >= 5 {
                keepalive = 0
                actionName = "reassert"
                _ = try? boostFans(smc, rpm: boostTarget)
            } else {
                actionName = "keepBoost"
            }
        case .stopBoost(let reason):
            actionName = "stopBoost(\(reason))"
            if canWrite {
                do { _ = try restoreAuto(smc) } catch {
                    printErr("macfan: restore failed: \(error)")
                    actionName += " FAILED"
                }
            }
        }
        if jsonLog {
            jsonPrint(DaemonLog(ts: df.string(from: now), hottestC: hot?.celsius, hottestKey: hot?.key,
                                phase: phase == .idle ? "idle" : "boosting", action: actionName,
                                fanRPM: fans.map(\.actualRPM)))
        } else {
            let t = hot.map { String(format: "%.1fC(%@)", $0.celsius, $0.key) } ?? "no-temp"
            let rpm = fans.map { String($0.actualRPM) }.joined(separator: "/")
            print("\(df.string(from: now)) temp=\(t) fans=\(rpm) \(phase == .idle ? "idle" : "BOOST") \(actionName)")
        }
        fflush(stdout)
        if once { break }
        Thread.sleep(forTimeInterval: max(0.2, interval))
    }
    if phase != .idle, getuid() == 0 {
        _ = try? restoreAuto(openSMC())
    }
}

// MARK: - Main

let argv = Array(CommandLine.arguments.dropFirst())
guard let cmd = argv.first else { usage() }
let o = parseOpts(Array(argv.dropFirst()))
let wantJSON = o.flags.contains("json")

switch cmd {
case "status":
    let smc = openSMC()
    let fans = readFans(smc)
    if wantJSON { jsonPrint(fans) }
    else if fans.isEmpty { print("no fans found (fanless model?)") } else { fanTable(fans) }
case "temps":
    let smc = openSMC()
    let cpu = (try? readCPUTemps(smc)) ?? []
    let gpu = (try? readGPUTemps(smc)) ?? []
    if wantJSON {
        struct T: Encodable { let cpu: [TempReading]; let gpu: [TempReading]; let hottest: TempReading? }
        jsonPrint(T(cpu: cpu, gpu: gpu, hottest: hottestCPU(cpu)))
    } else {
        tempTable(cpu: cpu, gpu: gpu)
    }
case "dump":
    let smc = openSMC()
    let probe = probeHardware(smc)
    if wantJSON { jsonPrint(probe) } else {
        print("model: \(probe.model)  root: \(probe.isRoot)")
        print("FNum: \(probe.fanCountSMC.map(String.init) ?? "absent")  Ftst: \(probe.ftstPresent ? "present" : "absent")")
        fanTable(probe.fans)
        tempTable(cpu: probe.cpuTemps, gpu: probe.gpuTemps)
    }
    if o.flags.contains("all") {
        let keys = smc.enumerateKeys()
        print("total keys: \(keys.count)")
        for k in keys.sorted() {
            if k.hasPrefix("F"), let (b, t) = try? smc.read(k) {
                let v = decodeRPM(bytes: b, type: t).map { String(format: "%.0f", $0) } ?? b.map { String(format: "%02x", $0) }.joined()
                print("\(k) [\(t)] \(v)")
            } else if k.hasPrefix("T"), let (b, t) = try? smc.read(k),
                      let c = decodeTemp(bytes: b, type: t), isPlausibleTemp(c) {
                print("\(k) [\(t)] \(String(format: "%.1fC", c))")
            } else {
                print(k)
            }
        }
    }
case "doctor":
    let smc = openSMC()
    let p = probeHardware(smc)
    print("model: \(p.model)")
    print("root: \(p.isRoot ? "yes" : "NO (writes need sudo)")")
    print("fans: \(p.fans.count)  FNum: \(p.fanCountSMC.map(String.init) ?? "absent")  Ftst: \(p.ftstPresent ? "present" : "absent")")
    for f in p.fans {
        print("  fan\(f.index): mode=\(f.mode) actual=\(f.actualRPM) min=\(f.minRPM) max=\(f.maxRPM) key=\(f.modeKey ?? "NONE")")
    }
    if let h = p.hottestCPU {
        print("hottest CPU: \(h.key) \(h.label) \(String(format: "%.1fC", h.celsius)) (\(p.cpuTemps.count) sensors)")
    } else {
        print("hottest CPU: NO READINGS (\(p.cpuTemps.count) sensors)")
    }
    var ok = true
    func verdict(_ name: String, _ pass: Bool) {
        print("\(pass ? "PASS" : "FAIL"): \(name)")
        if !pass { ok = false }
    }
    verdict("fans discovered", !p.fans.isEmpty)
    verdict("mode key writable path", p.fans.allSatisfy { $0.modeKey != nil })
    verdict("CPU temp available", p.hottestCPU != nil)
    verdict("running as root (for boost)", p.isRoot)
    if !ok { exit(1) }
case "boost", "max":
    let smc = openSMC()
    let fans = readFans(smc)
    if fans.isEmpty { fail("no fans found") }
    let rpm: Double
    if cmd == "max" {
        rpm = Double(fans.map(\.maxRPM).max() ?? 0)
    } else {
        guard let s = o.values["rpm"] else { fail("boost needs --rpm N, --rpm max, or --rpm N%", code: 64) }
        if powerPercent(in: s) != nil {
            rpm = 0
        } else if let v = resolveRPM(s, maxima: fans.map(\.maxRPM)) {
            rpm = v
        } else {
            fail("boost needs --rpm N, --rpm max, or --rpm N%", code: 64)
        }
    }
    let fan = o.values["fan"].flatMap(Int.init)
    let seconds = o.values["seconds"].flatMap(Double.init)
    if fan == nil, daemonIsRunning() {
        let rpmText = o.values["rpm"] ?? "max"
        do {
            let detail = try sendManualRequest(action: "boost", rpm: cmd == "max" ? "max" : rpmText, seconds: seconds ?? 86400)
            print("\(detail) (via daemon)")
            break
        } catch {
            printErr("macfan: daemon channel failed (\(error)), trying direct write")
        }
    }
    do {
        let pct = powerPercent(in: o.values["rpm"] ?? "")
        let res = try boostFans(smc, rpm: rpm, fan: fan, powerPercent: pct)
        if wantJSON { jsonPrint(res) } else {
            for r in res { print("fan \(r.fan): forced to \(r.targetRPM) rpm (min=\(r.minRPM) max=\(r.maxRPM))") }
        }
        if let s = seconds, s > 0 {
            signal(SIGINT, macfanSignalHandler)
            signal(SIGTERM, macfanSignalHandler)
            Thread.sleep(forTimeInterval: s)
            let back = try restoreAuto(smc, fan: fan)
            if !wantJSON { for r in back { print("fan \(r.fan): back to auto") } }
        }
    } catch let e as FanControlError {
        if case .needsRoot = e { fail(e.description, code: 2) }
        fail(e.description)
    } catch {
        fail("\(error)")
    }
case "auto":
    let smc = openSMC()
    let fan = o.values["fan"].flatMap(Int.init)
    if fan == nil, daemonIsRunning() {
        do {
            _ = try sendManualRequest(action: "auto", rpm: "max", seconds: 0)
            print("auto (via daemon)")
            break
        } catch {
            printErr("macfan: daemon channel failed (\(error)), trying direct write")
        }
    }
    do {
        let res = try restoreAuto(smc, fan: fan)
        if wantJSON { jsonPrint(res) } else {
            for r in res { print("fan \(r.fan): auto") }
        }
    } catch let e as FanControlError {
        if case .needsRoot = e { fail(e.description, code: 2) }
        fail(e.description)
    } catch {
        fail("\(error)")
    }
case "daemon":
    runDaemon(o)
case "install-daemon":
    var exe = CommandLine.arguments[0]
    if !exe.hasPrefix("/") {
        exe = FileManager.default.currentDirectoryPath + "/" + exe
    }
    exe = URL(fileURLWithPath: exe).standardized.path
    guard FileManager.default.fileExists(atPath: exe) else { fail("cannot locate own binary at \(exe)") }
    let it = Double(o.values["trigger"] ?? "70") ?? 70
    let ir = Double(o.values["release"] ?? "60") ?? 60
    let im = Double(o.values["minutes"] ?? "2") ?? 2
    let rpmText = o.values["rpm"] ?? "max"
    if rpmText != "max", Double(rpmText) == nil { fail("--rpm must be 'max' or a number", code: 64) }
    do {
        _ = try BoostConfig(triggerC: it, releaseC: ir, maxBoostSeconds: im * 60).validated()
    } catch {
        fail("bad config: \(error)", code: 64)
    }
    let script = daemonInstallScript(sourceBinary: exe, trigger: it, release: ir, minutes: im, rpm: rpmText)
    if o.flags.contains("print") {
        print(script)
        break
    }
    if o.flags.contains("print-setup") {
        print(daemonSetupScript(user: NSUserName(), trigger: it, release: ir, minutes: im, rpm: rpmText))
        break
    }
    if getuid() != 0 { fail("install-daemon needs root", code: 2) }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", script]
    do { try p.run() } catch { fail("install failed to launch: \(error)") }
    p.waitUntilExit()
    if p.terminationStatus != 0 { fail("install script failed (code \(p.terminationStatus))") }
    print("daemon installed: trigger=\(it)C release=\(ir)C minutes=\(im) rpm=\(rpmText)")
case "uninstall-daemon":
    if getuid() != 0 { fail("uninstall-daemon needs root", code: 2) }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", daemonRemoveScript()]
    do { try p.run() } catch { fail("uninstall failed to launch: \(error)") }
    p.waitUntilExit()
    if p.terminationStatus != 0 { fail("uninstall script failed (code \(p.terminationStatus))") }
    print("daemon uninstalled, fans restored to auto")
case "manual":
    guard let rpmText = o.values["rpm"] else { fail("manual needs --rpm max|N --seconds S", code: 64) }
    if rpmText != "max", Double(rpmText) == nil { fail("--rpm must be 'max' or a number", code: 64) }
    guard let s = o.values["seconds"], let secs = Double(s), secs > 0 else {
        fail("manual needs --seconds S (positive)", code: 64)
    }
    do {
        let detail = try sendManualRequest(action: "boost", rpm: rpmText, seconds: secs)
        print(detail)
    } catch {
        fail("\(error)")
    }
default:
    usage()
}
