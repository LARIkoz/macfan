import AppKit
import MacFanSMC
import SwiftUI

// MacFanBar: menu-bar monitor + control for the macfan engine.
// Reads run in-process (no privilege needed); writes shell out to the
// sibling macfan binary with administrator privileges.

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

@MainActor
final class FanModel: ObservableObject {
    @Published var hottest: String = "--"
    @Published var fansLine: String = "--"
    @Published var modeLine: String = "--"
    @Published var daemonLine: String = "daemon: stopped"
    @Published var lastError: String = ""
    @AppStorage("trigger") var trigger = 80.0
    @AppStorage("releaseTemp") var releaseTemp = 60.0
    @AppStorage("boostMinutes") var boostMinutes = 2.0
    @AppStorage("boostRPMText") var boostRPMText = "max"

    private var smc: SMCConnection?

    func refresh() {
        if smc == nil { smc = try? SMCConnection() }
        guard let smc else { lastError = "no SMC"; return }
        let cpu = (try? readCPUTemps(smc)) ?? []
        if let h = hottestCPU(cpu) {
            hottest = String(format: "%.1fC %@ (%d sensors)", h.celsius, h.key, cpu.count)
        } else {
            hottest = "no temp"
        }
        let fans = readFans(smc)
        fansLine = fans.isEmpty ? "no fans" : fans.map { "\($0.actualRPM)" }.joined(separator: " / ") + " rpm"
        modeLine = fans.isEmpty ? "" : fans.map(\.mode).joined(separator: ", ")
        let pid = runShell("cat /tmp/macfan-daemon.pid 2>/dev/null").trimmingCharacters(in: .whitespacesAndNewlines)
        if !pid.isEmpty, runShell("kill -0 \(pid) 2>/dev/null && echo alive") .contains("alive") {
            daemonLine = "daemon: running (pid \(pid))"
        } else {
            daemonLine = "daemon: stopped"
        }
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

    func startDaemon() {
        lastError = ""
        let cmd = "nohup '\(siblingMacfan())' daemon --trigger \(trigger) --release \(releaseTemp) --minutes \(boostMinutes) --rpm \(boostRPMText) >/tmp/macfan-daemon.log 2>&1 & echo $! > /tmp/macfan-daemon.pid"
        let (_, code) = runPrivileged(cmd)
        if code != 0 { lastError = "daemon start failed (code \(code))" }
        refresh()
    }

    func stopDaemon() {
        lastError = ""
        let (_, code) = runPrivileged("kill $(cat /tmp/macfan-daemon.pid 2>/dev/null) 2>/dev/null; '\(siblingMacfan())' auto; rm -f /tmp/macfan-daemon.pid")
        if code != 0 { lastError = "daemon stop failed (code \(code))" }
        refresh()
    }
}

struct MenuView: View {
    @ObservedObject var model: FanModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Hottest CPU: \(model.hottest)").font(.headline)
            Text("Fans: \(model.fansLine) [\(model.modeLine)]")
            Text(model.daemonLine).foregroundStyle(.secondary)
            Divider()
            HStack {
                Text("Trigger").frame(width: 70, alignment: .leading)
                TextField("80", value: $model.trigger, format: .number).frame(width: 60)
                Text("C")
            }
            HStack {
                Text("Release").frame(width: 70, alignment: .leading)
                TextField("60", value: $model.releaseTemp, format: .number).frame(width: 60)
                Text("C")
            }
            HStack {
                Text("Minutes").frame(width: 70, alignment: .leading)
                TextField("2", value: $model.boostMinutes, format: .number).frame(width: 60)
                Text("min")
            }
            HStack {
                Text("RPM").frame(width: 70, alignment: .leading)
                TextField("max", text: $model.boostRPMText).frame(width: 60)
            }
            Divider()
            HStack {
                Button("Boost now") { model.boost() }
                Button("Auto") { model.restoreAuto() }
            }
            HStack {
                Button("Start daemon") { model.startDaemon() }
                Button("Stop daemon") { model.stopDaemon() }
            }
            if !model.lastError.isEmpty {
                Text(model.lastError).foregroundStyle(.red).font(.caption)
            }
            Divider()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        .padding()
        .frame(width: 300)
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
        MenuBarExtra("MacFan", systemImage: "fan") {
            MenuView(model: model)
        }
    }
}
