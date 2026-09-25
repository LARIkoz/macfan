import AppKit
import MacFanUI
import SwiftUI

// Thin menu-bar shell; all state and actions live in FanModel (tested).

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
        .task { model.refresh() }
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
