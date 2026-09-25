import AppKit
import MacFanSMC
import SwiftUI

// MacFanBar: minimal menu-bar monitor + control.
// Reads run in-process (no privilege needed); writes shell out to the
// sibling macfan binary with administrator privileges.

let loginItemLabel = "local.macfan.bar"

func siblingMacfan() -> String {
    let exe = Bundle.main.executableURL?.deletingLastPathComponent()
    return exe?.appendingPathComponent("macfan").path ?? "/usr/local/bin/macfan"
}

func appleScriptQuote(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

@discardableResult
func runPrivileged(_ shell: String) -> (out: String, code: Int32) {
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

func runShell(_ shell: String) -> String {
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

func loginItemPlist() -> URL {
    FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/LaunchAgents/\(loginItemLabel).plist")
}

func appLaunchPath() -> String {
    let bundle = Bundle.main.bundleURL.path
    if bundle.hasSuffix(".app") { return bundle }
    return Bundle.main.executableURL?.path ?? bundle
}

@MainActor
final class FanModel: ObservableObject {
    @Published var menuTitle = "--"
    @Published var statusLine = "reading…"
    @Published var daemonRunning = false
    @Published var loginItemOn = false
    @Published var lastError = ""
    @AppStorage("trigger") var trigger = 80.0
    @AppStorage("releaseTemp") var releaseTemp = 60.0
    @AppStorage("boostMinutes") var boostMinutes = 2.0
    @AppStorage("boostRPMText") var boostRPMText = "max"

    private var smc: SMCConnection?

    func refresh() {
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

    func boost() {
        lastError = ""
        let (_, code) = runPrivileged("'\(siblingMacfan())' boost --rpm \(boostRPMText)")
        if code != 0 { lastError = "boost failed (code \(code))" }
        refresh()
    }

    func restoreAuto() {
        lastError = ""
        let (_, code) = runPrivileged("'\(siblingMacfan())' auto")
        if code != 0 { lastError = "auto failed (code \(code))" }
        refresh()
    }

    func toggleDaemon() {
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

    func toggleLoginItem() {
        lastError = ""
        let plist = loginItemPlist()
        if loginItemOn {
            let uid = runShell("id -u").trimmingCharacters(in: .whitespacesAndNewlines)
            _ = runShell("launchctl bootout gui/\(uid)/\(loginItemLabel) 2>/dev/null")
            try? FileManager.default.removeItem(at: plist)
        } else {
            let target = appLaunchPath()
            let args = target.hasSuffix(".app")
                ? "<string>/usr/bin/open</string><string>-a</string><string>\(target)</string>"
                : "<string>\(target)</string>"
            let body = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0"><dict>
            <key>Label</key><string>\(loginItemLabel)</string>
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

struct MenuView: View {
    @ObservedObject var model: FanModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.statusLine).font(.headline).lineLimit(1)
            HStack {
                Button("Boost now") { model.boost() }
                Button("Auto") { model.restoreAuto() }
                Spacer()
                Button(model.daemonRunning ? "Stop auto" : "Start auto") { model.toggleDaemon() }
            }
            Toggle("Launch at login", isOn: Binding(
                get: { model.loginItemOn },
                set: { _ in model.toggleLoginItem() }
            ))
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                GridRow {
                    Text("Trigger").foregroundStyle(.secondary)
                    TextField("80", value: $model.trigger, format: .number).frame(width: 56)
                    Text("C").foregroundStyle(.secondary)
                }
                GridRow {
                    Text("Release").foregroundStyle(.secondary)
                    TextField("60", value: $model.releaseTemp, format: .number).frame(width: 56)
                    Text("C").foregroundStyle(.secondary)
                }
                GridRow {
                    Text("Boost").foregroundStyle(.secondary)
                    TextField("2", value: $model.boostMinutes, format: .number).frame(width: 56)
                    Text("min").foregroundStyle(.secondary)
                }
                GridRow {
                    Text("Fan RPM").foregroundStyle(.secondary)
                    TextField("max", text: $model.boostRPMText).frame(width: 56)
                    Text("").foregroundStyle(.secondary)
                }
            }
            if !model.lastError.isEmpty {
                Text(model.lastError).foregroundStyle(.red).font(.caption).lineLimit(2)
            }
            Divider()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        .padding(12)
        .frame(width: 280)
        .task {
            while !Task.isCancelled {
                model.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

@main
struct MacFanBarApp: App {
    @StateObject private var model = FanModel()

    var body: some Scene {
        MenuBarExtra {
            MenuView(model: model)
        } label: {
            Text(model.menuTitle)
        }
    }
}
