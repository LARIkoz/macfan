import Foundation

// Promptless manual-control channel between the menu and the root daemon.
// The menu writes a request file (unprivileged); the daemon polls it each
// tick, executes with its root privileges, and writes a result file.
// Every request carries a unique id so replays and stale files are ignored.

public let manualRequestPath = "/tmp/macfan-request.json"
public let manualResultPath = "/tmp/macfan-result.json"
/// Menu writes this; the root daemon rereads it every poll. Launch arguments
/// stay as the boot fallback for the gap before the menu is open.
public let autoConfigPath = "/tmp/macfan-auto.json"
/// "off" means the temperature rule is paused. Missing file means the rule is on.
/// Stop auto-boost writes this. It must not be the same act as releasing a power hold.
public let autoPolicyPath = "/tmp/macfan-policy"

public func writeAutoPolicy(enabled: Bool, path: String = autoPolicyPath) throws {
    try (enabled ? "on" : "off").write(toFile: path, atomically: true, encoding: .utf8)
}

public func readAutoPolicy(path: String = autoPolicyPath) -> Bool {
    guard let raw = try? String(contentsOfFile: path, encoding: .utf8) else { return true }
    return raw.trimmingCharacters(in: .whitespacesAndNewlines) != "off"
}

public struct AutoConfig: Codable, Equatable, Sendable {
    public var trigger: Double
    public var release: Double
    public var minutes: Double
    public var rpm: String
    public init(trigger: Double, release: Double, minutes: Double, rpm: String) {
        self.trigger = trigger
        self.release = release
        self.minutes = minutes
        self.rpm = rpm
    }
}

public func writeAutoConfig(_ config: AutoConfig, path: String = autoConfigPath) throws {
    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    try enc.encode(config).write(to: URL(fileURLWithPath: path), options: .atomic)
}

public func readAutoConfig(path: String = autoConfigPath) -> AutoConfig? {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
    return try? JSONDecoder().decode(AutoConfig.self, from: data)
}

/// nil when the file cannot be a boost policy (release not below trigger,
/// non-positive cap, or an RPM that is neither "max" nor a number).
public func boostConfig(from file: AutoConfig, pollSeconds: TimeInterval) -> BoostConfig? {
    let rpm: Double?
    if file.rpm == "max" {
        rpm = nil
    } else if let n = Double(file.rpm), n > 0 {
        rpm = n
    } else {
        return nil
    }
    guard file.minutes > 0 else { return nil }
    return try? BoostConfig(triggerC: file.trigger, releaseC: file.release,
                            maxBoostSeconds: file.minutes * 60,
                            pollSeconds: pollSeconds, boostRPM: rpm).validated()
}

public struct ManualRequest: Sendable, Codable {
    public let id: String
    public let action: String // "boost" | "auto"
    public let rpm: String // number or "max"
    public let seconds: Double
    public init(id: String = UUID().uuidString, action: String, rpm: String, seconds: Double) {
        self.id = id; self.action = action; self.rpm = rpm; self.seconds = seconds
    }
}

public struct ManualResult: Sendable, Codable {
    public let id: String
    public let ok: Bool
    public let detail: String
    public init(id: String, ok: Bool, detail: String) {
        self.id = id; self.ok = ok; self.detail = detail
    }
}

public enum ManualChannelError: Error, CustomStringConvertible, Sendable {
    case daemonNotResponding
    case daemonRejected(String)

    public var description: String {
        switch self {
        case .daemonNotResponding: return "daemon not responding (is Start auto on?)"
        case .daemonRejected(let d): return d.isEmpty ? "daemon rejected request" : d
        }
    }
}

public func writeManualRequest(_ r: ManualRequest, path: String = manualRequestPath) throws {
    let d = try JSONEncoder().encode(r)
    try d.write(to: URL(fileURLWithPath: path), options: .atomic)
}

public func readManualRequest(path: String = manualRequestPath) -> ManualRequest? {
    guard let d = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
    return try? JSONDecoder().decode(ManualRequest.self, from: d)
}

/// Read-and-delete: a request is a one-shot command. Deleting on read gives
/// at-most-once semantics, so a stale file can't trigger a phantom boost
/// on the next daemon (re)start.
public func claimManualRequest(path: String = manualRequestPath) -> ManualRequest? {
    guard let req = readManualRequest(path: path) else { return nil }
    try? FileManager.default.removeItem(atPath: path)
    return req
}

public func writeManualResult(_ r: ManualResult, path: String = manualResultPath) throws {
    let d = try JSONEncoder().encode(r)
    try d.write(to: URL(fileURLWithPath: path), options: .atomic)
}

public func readManualResult(path: String = manualResultPath) -> ManualResult? {
    guard let d = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
    return try? JSONDecoder().decode(ManualResult.self, from: d)
}

/// Send a manual request and wait for the daemon's matching result.
public func sendManualRequest(action: String, rpm: String, seconds: Double,
                              timeout: TimeInterval = 4,
                              requestPath: String = manualRequestPath,
                              resultPath: String = manualResultPath) throws -> String {
    let req = ManualRequest(action: action, rpm: rpm, seconds: seconds)
    try writeManualRequest(req, path: requestPath)
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if let res = readManualResult(path: resultPath), res.id == req.id {
            guard res.ok else { throw ManualChannelError.daemonRejected(res.detail) }
            return res.detail
        }
        Thread.sleep(forTimeInterval: 0.1)
    }
    throw ManualChannelError.daemonNotResponding
}

/// Resolve an RPM selector ("max" or number) against per-fan maxima.
public func resolveRPM(_ text: String, maxima: [Int]) -> Double? {
    if text == "max" { return Double(maxima.max() ?? 0) }
    return Double(text)
}
