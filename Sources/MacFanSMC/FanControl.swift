import Foundation

// Fan write path. Direct mode-key writes work on M1; newer SoCs may need
// the Ftst diagnostic unlock first, so direct is tried before Ftst.

public enum FanControlError: Error, CustomStringConvertible, Sendable {
    case needsRoot
    case noFans
    case noModeKey(fan: Int)
    case noTargetKey(fan: Int)
    case unlockTimeout(fan: Int)

    public var description: String {
        switch self {
        case .needsRoot: return "fan writes need root; re-run under sudo"
        case .noFans: return "no fans found on this machine"
        case .noModeKey(let f): return "fan \(f) has no mode key (probed \(modeKeyCandidates(f).joined(separator: ", ")))"
        case .noTargetKey(let f): return "fan \(f) has no writable target key F\(f)Tg"
        case .unlockTimeout(let f): return "Ftst unlock timed out on fan \(f)"
        }
    }
}

public func requireRoot() throws {
    if getuid() != 0 { throw FanControlError.needsRoot }
}

public func clampRPM(_ rpm: Double, fan: FanStatus) -> Int {
    guard fan.maxRPM > 0 else { return Int(rpm.rounded()) }
    let lo = max(0, fan.minRPM)
    return Int(min(max(rpm, Double(lo)), Double(fan.maxRPM)).rounded())
}

/// 0% is this fan's minimum, 100% its maximum. The SMC rejects a target
/// below min, so 0% cannot mean "stopped".
public func rpmForPowerPercent(_ percent: Int, minRPM: Int, maxRPM: Int) -> Int {
    let p = min(100, max(0, percent))
    guard maxRPM > minRPM else { return max(0, maxRPM) }
    return minRPM + (maxRPM - minRPM) * p / 100
}

/// Snap a fan target to 25/50/75/100. nil when it isn't one of those steps
/// (including the minimum, which is Mac's own floor, not a power mode).
public func nearestPowerStep(targetRPM: Int, minRPM: Int, maxRPM: Int) -> Int? {
    guard maxRPM > minRPM else { return nil }
    let pct = Double(targetRPM - minRPM) / Double(maxRPM - minRPM) * 100
    let steps = [25, 50, 75, 100]
    guard let best = steps.min(by: { abs(Double($0) - pct) < abs(Double($1) - pct) }) else { return nil }
    return abs(Double(best) - pct) <= 12 ? best : nil
}

/// "25%" → 25. Anything else, including "max" and a bare number, is nil.
public func powerPercent(in text: String) -> Int? {
    let t = text.trimmingCharacters(in: .whitespaces)
    guard t.hasSuffix("%"), let n = Int(t.dropLast()), (0...100).contains(n) else { return nil }
    return n
}

/// Force one fan to manual mode, with Ftst fallback when direct fails.
public func enableManualMode(_ smc: SMCConnection, fan: Int, ftstTimeout: TimeInterval = 10) throws {
    guard let modeKey = resolveModeKey(smc, fan) else { throw FanControlError.noModeKey(fan: fan) }
    do {
        try smc.write(modeKey, bytes: [1])
        return
    } catch {
        guard smc.hasKey("Ftst") else { throw error }
    }
    try smc.write("Ftst", bytes: [1])
    Thread.sleep(forTimeInterval: 0.5)
    let deadline = Date().addingTimeInterval(ftstTimeout)
    while true {
        do {
            try smc.write(modeKey, bytes: [1])
            return
        } catch {
            if Date() >= deadline { throw FanControlError.unlockTimeout(fan: fan) }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }
}

public func writeTargetRPM(_ smc: SMCConnection, fan: Int, rpm: Double) throws {
    let key = "F\(fan)Tg"
    let info = try? smc.keyInfo(key)
    guard let info else { throw FanControlError.noTargetKey(fan: fan) }
    let type = smcFourCCString(info.type)
    guard let bytes = encodeRPM(rpm, type: type) else { throw SMCError.badType(type) }
    try smc.write(key, bytes: bytes)
}

public struct BoostResult: Sendable, Encodable {
    public let fan: Int
    public let mode: String
    public let targetRPM: Int
    public let minRPM: Int
    public let maxRPM: Int

    enum CodingKeys: String, CodingKey {
        case fan, mode
        case targetRPM = "target_rpm"
        case minRPM = "min_rpm"
        case maxRPM = "max_rpm"
    }
}

/// Force fans to a target RPM. Pass nil to select every fan.
/// `powerPercent` sets each fan to that fraction of its own min…max span
/// and ignores `rpm`.
public func boostFans(_ smc: SMCConnection, rpm: Double, fan: Int? = nil, powerPercent: Int? = nil) throws -> [BoostResult] {
    try requireRoot()
    let fans = readFans(smc)
    guard !fans.isEmpty else { throw FanControlError.noFans }
    let targets: [FanStatus]
    if let fan {
        guard fan >= 0, fan < fans.count else { throw FanControlError.noModeKey(fan: fan) }
        targets = [fans[fan]]
    } else {
        targets = fans
    }
    var out: [BoostResult] = []
    for f in targets {
        let clamped = powerPercent.map { rpmForPowerPercent($0, minRPM: f.minRPM, maxRPM: f.maxRPM) }
            ?? clampRPM(rpm, fan: f)
        try enableManualMode(smc, fan: f.index)
        try writeTargetRPM(smc, fan: f.index, rpm: Double(clamped))
        out.append(BoostResult(fan: f.index, mode: "forced", targetRPM: clamped, minRPM: f.minRPM, maxRPM: f.maxRPM))
    }
    return out
}

/// Return fans to macOS thermal control. The target is parked at minimum
/// first so a failed mode write cannot leave a fan pinned high.
public func restoreAuto(_ smc: SMCConnection, fan: Int? = nil) throws -> [BoostResult] {
    try requireRoot()
    let fans = readFans(smc)
    guard !fans.isEmpty else { throw FanControlError.noFans }
    let targets: [FanStatus]
    if let fan {
        guard fan >= 0, fan < fans.count else { throw FanControlError.noModeKey(fan: fan) }
        targets = [fans[fan]]
    } else {
        targets = fans
    }
    var out: [BoostResult] = []
    for f in targets {
        guard let modeKey = resolveModeKey(smc, f.index) else { throw FanControlError.noModeKey(fan: f.index) }
        if f.minRPM > 0 {
            try? writeTargetRPM(smc, fan: f.index, rpm: Double(f.minRPM))
        }
        try smc.write(modeKey, bytes: [0])
        out.append(BoostResult(fan: f.index, mode: "auto", targetRPM: f.targetRPM, minRPM: f.minRPM, maxRPM: f.maxRPM))
    }
    if smc.hasKey("Ftst") {
        try? smc.write("Ftst", bytes: [0])
    }
    return out
}

/// Best-effort emergency restore that never throws; for signal handlers.
public func emergencyRestoreAuto() {
    guard getuid() == 0, let smc = try? SMCConnection() else { return }
    for f in readFans(smc) {
        if let mk = f.modeKey {
            if f.minRPM > 0 { try? writeTargetRPM(smc, fan: f.index, rpm: Double(f.minRPM)) }
            try? smc.write(mk, bytes: [0])
        }
    }
    if smc.hasKey("Ftst") { try? smc.write("Ftst", bytes: [0]) }
}
