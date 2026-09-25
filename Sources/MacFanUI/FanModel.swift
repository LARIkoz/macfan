import AppKit
import Foundation
import MacFanSMC
import SwiftUI

// FanModel: all menu-bar state and control actions. Lives in a library
// target so the real control code (not copies of it) is unit-tested.

public let loginItemLabel = "local.macfan.bar"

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
        let pid = runShell("cat /tmp/macfan-daemon.pid 2>/dev/null").trimmingCharacters(in: .whitespacesAndNewlines)
        daemonRunning = !pid.isEmpty && runShell("kill -0 \(pid) 2>/dev/null && echo alive").contains("alive")
        loginItemOn = FileManager.default.fileExists(atPath: loginItemPlist().path)
    }

    public func boost() {
        lastError = ""
        let (_, code) = runPrivileged("'\(siblingMacfan())' boost --rpm \(boostRPMText)")
        if code != 0 { lastError = "boost failed (code \(code))" }
        refresh()
    }

    public func restoreAuto() {
        lastError = ""
        let (_, code) = runPrivileged("'\(siblingMacfan())' auto")
        if code != 0 { lastError = "auto failed (code \(code))" }
        refresh()
    }

    public func toggleDaemon() {
        lastError = ""
        if daemonRunning {
            let (_, code) = runPrivileged("kill $(cat /tmp/macfan-daemon.pid 2>/dev/null) 2>/dev/null; '\(siblingMacfan())' auto; rm -f /tmp/macfan-daemon.pid")
            if code != 0 { lastError = "daemon stop failed (code \(code))" }
        } else {
            let cmd = "nohup '\(siblingMacfan())' daemon --trigger \(trigger) --release \(releaseTemp) --minutes \(boostMinutes) --rpm \(boostRPMText) >/tmp/macfan-daemon.log 2>&1 & echo $! > /tmp/macfan-daemon.pid"
            let (_, code) = runPrivileged(cmd)
            if code != 0 { lastError = "daemon start failed (code \(code))" }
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
