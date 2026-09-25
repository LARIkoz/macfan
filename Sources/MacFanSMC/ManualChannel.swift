import Foundation

// Promptless manual-control channel between the menu and the root daemon.
// The menu writes a request file (unprivileged); the daemon polls it each
// tick, executes with its root privileges, and writes a result file.
// Every request carries a unique id so replays and stale files are ignored.

public let manualRequestPath = "/tmp/macfan-request.json"
public let manualResultPath = "/tmp/macfan-result.json"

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
