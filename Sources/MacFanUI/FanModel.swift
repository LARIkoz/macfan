import AppKit
import Foundation
import MacFanSMC
import SwiftUI

// FanModel: all menu-bar state and control actions. Lives in a library
// target so the real control code (not copies of it) is unit-tested.

public let loginItemLabel = "local.macfan.bar"
public let daemonLabel = "local.macfan.daemon"
public let daemonPlistPath = "/Library/LaunchDaemons/\(daemonLabel).plist"
public let daemonBinPath = "/usr/local/bin/macfan"

/// LaunchDaemon plist for the auto-boost daemon. The daemon must be hosted
/// by launchd: background jobs nohup'd from an admin osascript die with
/// the AppleScript session before producing any output.
public func daemonPlistBody(binary: String = daemonBinPath, trigger: Double, release: Double, minutes: Double, rpm: String) -> String {
    """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0"><dict>
    <key>Label</key><string>\(daemonLabel)</string>
    <key>ProgramArguments</key><array><string>\(binary)</string><string>daemon</string><string>--trigger</string><string>\(trigger)</string><string>--release</string><string>\(release)</string><string>--minutes</string><string>\(minutes)</string><string>--rpm</string><string>\(rpm)</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>StandardOutPath</key><string>/tmp/macfan-daemon.log</string>
    <key>StandardErrorPath</key><string>/tmp/macfan-daemon.log</string>
    </dict></plist>
    """
}

public func daemonInstallScript(sourceBinary: String, trigger: Double, release: Double, minutes: Double, rpm: String) -> String {
    "mkdir -p /usr/local/bin && cp '\(sourceBinary)' \(daemonBinPath) && chown root:wheel \(daemonBinPath) && chmod 755 \(daemonBinPath)"
        + " && printf '%s' '\(daemonPlistBody(trigger: trigger, release: release, minutes: minutes, rpm: rpm))' > \(daemonPlistPath)"
        + " && chown root:wheel \(daemonPlistPath) && chmod 644 \(daemonPlistPath)"
        + " && launchctl bootout system/\(daemonLabel) 2>/dev/null; launchctl bootstrap system \(daemonPlistPath)"
        + " && rm -f /tmp/macfan-daemon.pid"
}

public func daemonRemoveScript() -> String {
    "launchctl bootout system/\(daemonLabel) 2>/dev/null; rm -f \(daemonPlistPath) /tmp/macfan-daemon.pid; '\(daemonBinPath)' auto 2>/dev/null; true"
}

/// Unprivileged daemon status: plist installed and launchd runs the job.
public func daemonIsRunning() -> Bool {
    guard FileManager.default.fileExists(atPath: daemonPlistPath) else { return false }
    let out = runShell("launchctl print system/\(daemonLabel) 2>&1")
    if out.contains("Could not find service") || out.contains("Bad request") { return false }
    return out.contains("state = running")
}

public func siblingMacfan() -> String {
    let exe = Bundle.main.executableURL?.deletingLastPathComponent()
    return exe?.appendingPathComponent("macfan").path ?? "/usr/local/bin/macfan"
}

public func appleScriptQuote(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

@discardableResult
public func runPrivileged(_ shell: String) -> (out: String, code: Int32) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = ["-e", "do shell script \(appleScriptQuote(shell)) with administrator privileges"]
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { return ("launch failed: \(error)", 1) }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (String(data: data, encoding: .utf8) ?? "", p.terminationStatus)
}

public func runShell(_ shell: String) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", shell]
    let pipe = Pipe()
    p.standardOutput = pipe
    do { try p.run() } catch { return "" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(data: data, encoding: .utf8) ?? ""
}

public func loginItemPlist(label: String = loginItemLabel) -> URL {
    FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents/\(label).plist")
}

public func appLaunchPath() -> String {
    let bundle = Bundle.main.bundleURL.path
    if bundle.hasSuffix(".app") { return bundle }
    return Bundle.main.executableURL?.path ?? bundle
}

@MainActor
public final class FanModel: ObservableObject {
    @Published public var menuTitle = "--"
    @Published public var statusLine = "reading…"
    @Published public var daemonRunning = false
    @Published public var loginItemOn = false
    @Published public var lastError = ""
    @AppStorage("trigger") public var trigger = 80.0
    @AppStorage("releaseTemp") public var releaseTemp = 60.0
    @AppStorage("boostMinutes") public var boostMinutes = 2.0
    @AppStorage("boostRPMText") public var boostRPMText = "max"

    private var smc: SMCConnection?

    public init() {
        refresh()
        Task { [weak self] in
            while let self, !Task.isCancelled {
                self.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    public func refresh() {
        if smc == nil { smc = try? SMCConnection() }
        guard let smc else { statusLine = "no SMC"; return }
        let cpu = (try? readCPUTemps(smc)) ?? []
        let fans = readFans(smc)
        if let h = hottestCPU(cpu) {
            menuTitle = String(format: "%.0f°", h.celsius)
            let rpm = fans.isEmpty ? "no fans" : fans.map { String($0.actualRPM) }.joined(separator: "/") + " rpm"
            statusLine = String(format: "%.1fC %@ · %@", h.celsius, h.key, rpm)
        } else {
            menuTitle = "--"
            statusLine = "no temp"
        }
        daemonRunning = daemonIsRunning()
        loginItemOn = FileManager.default.fileExists(atPath: loginItemPlist().path)
    }

    /// Merge a privileged script's stderr into its stdout so failures
    /// arrive with a diagnosis instead of a bare exit code.
    private func runDiagnosed(_ script: String) -> (out: String, code: Int32) {
        runPrivileged("{ \(script); } 2>&1")
    }

    private func failure(_ what: String, _ r: (out: String, code: Int32)) {
        let detail = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
        lastError = detail.isEmpty
            ? "\(what) failed (code \(r.code))"
            : "\(what) failed: \(detail.prefix(200))"
    }

    public func boost() {
        lastError = ""
        if daemonRunning {
            do {
                _ = try sendManualRequest(action: "boost", rpm: boostRPMText, seconds: boostMinutes * 60)
            } catch {
                lastError = "\(error)"
            }
        } else {
            let r = runDiagnosed("'\(siblingMacfan())' boost --rpm \(boostRPMText)")
            if r.code != 0 { failure("boost", r) }
        }
        refresh()
    }

    public func restoreAuto() {
        lastError = ""
        if daemonRunning {
            do {
                _ = try sendManualRequest(action: "auto", rpm: boostRPMText, seconds: 0)
            } catch {
                lastError = "\(error)"
            }
        } else {
            let r = runDiagnosed("'\(siblingMacfan())' auto")
            if r.code != 0 { failure("auto", r) }
        }
        refresh()
    }

    public func toggleDaemon() {
        lastError = ""
        if daemonRunning {
            let r = runDiagnosed(daemonRemoveScript())
            if r.code != 0 { failure("daemon stop", r) }
        } else {
            let r = runDiagnosed(daemonInstallScript(
                sourceBinary: siblingMacfan(), trigger: trigger,
                release: releaseTemp, minutes: boostMinutes, rpm: boostRPMText))
            if r.code != 0 { failure("daemon start", r) }
        }
        refresh()
    }

    public func toggleLoginItem(label: String = loginItemLabel, target: String? = nil) {
        lastError = ""
        let plist = loginItemPlist(label: label)
        if FileManager.default.fileExists(atPath: plist.path) {
            let uid = runShell("id -u").trimmingCharacters(in: .whitespacesAndNewlines)
            _ = runShell("launchctl bootout gui/\(uid)/\(label) 2>/dev/null")
            try? FileManager.default.removeItem(at: plist)
        } else {
            let launchTarget = target ?? appLaunchPath()
            let args = launchTarget.hasSuffix(".app")
                ? "<string>/usr/bin/open</string><string>-a</string><string>\(launchTarget)</string>"
                : "<string>\(launchTarget)</string>"
            let body = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0"><dict>
            <key>Label</key><string>\(label)</string>
            <key>ProgramArguments</key><array>\(args)</array>
            <key>RunAtLoad</key><true/>
            </dict></plist>
            """
            do {
                try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
                try body.write(to: plist, atomically: true, encoding: .utf8)
                _ = runShell("launchctl bootstrap gui/$(id -u) '\(plist.path)' 2>&1")
            } catch {
                lastError = "login item failed: \(error)"
            }
        }
        refresh()
    }
}
