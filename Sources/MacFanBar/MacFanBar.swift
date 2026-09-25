import AppKit
import MacFanUI
import SwiftUI

// Thin menu-bar shell; all state and actions live in FanModel (tested).
// Deliberately vertical: multi-column containers misrender in this popover,
// so every row is a single full-width element.

struct SettingRow: View {
    let label: String
    @Binding var text: String
    var onSubmit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            TextField("", text: $text, onCommit: onSubmit)
                .textFieldStyle(.roundedBorder)
        }
    }
}

struct MenuView: View {
    @ObservedObject var model: FanModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.pill)
                .font(.title3.bold())
                .foregroundStyle(model.boosting ? .orange : .secondary)
            Text(model.statusLine)
                .font(.callout)
                .foregroundStyle(.primary)
                .lineLimit(1)
            Divider()
            Button("Boost now") { model.boost() }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
            Button("Fans auto") { model.restoreAuto() }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
            Button(model.daemonRunning ? "Stop auto-boost" : "Start auto-boost") { model.toggleDaemon() }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
            Toggle("Launch at login", isOn: Binding(
                get: { model.loginItemOn },
                set: { _ in model.toggleLoginItem() }
            ))
            Divider()
            SettingRow(label: "Trigger temp (°C)", text: $model.triggerText) { model.commitSettings() }
            SettingRow(label: "Release temp (°C)", text: $model.releaseText) { model.commitSettings() }
            SettingRow(label: "Boost minutes", text: $model.minutesText) { model.commitSettings() }
            SettingRow(label: "Fan RPM (number or max)", text: $model.rpmText) { model.commitSettings() }
            if !model.lastError.isEmpty {
                Text(model.lastError).foregroundStyle(.red).font(.caption).lineLimit(3)
            }
            Divider()
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .frame(maxWidth: .infinity)
        }
        .padding(14)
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
        // Window style is mandatory: the automatic style flattens controls
        // into native menu rows (buttons lose bezels, text fields vanish).
        .menuBarExtraStyle(.window)
    }
}
