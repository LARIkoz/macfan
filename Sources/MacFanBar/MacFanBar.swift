import AppKit
import MacFanUI
import SwiftUI

// Thin menu-bar shell; all state and actions live in FanModel (tested).
// Deliberately vertical: multi-column containers misrender in this popover,
// so every row is a single full-width element.

struct SettingRow: View {
    let label: String
    @Binding var text: String
    var onEdit: () -> Void
    var onSubmit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("", text: $text, onCommit: onSubmit)
                .textFieldStyle(.roundedBorder)
                .font(.body.monospacedDigit())
                .onChange(of: text) { _ in onEdit() }
        }
    }
}

/// Bordered macOS buttons size to their title. The label has to claim the
/// column width or Boost / Fans auto / Stop sit as three different pills.
private struct PowerStep: View {
    let percent: Int
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            Text("\(percent)")
                .font(.callout.monospacedDigit())
                .frame(maxWidth: .infinity)
        }
        .controlSize(.regular)
        if selected {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }
}

private struct ColumnButton: View {
    let title: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        if prominent {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }
}

struct MenuView: View {
    @ObservedObject var model: FanModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("MacFan")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(model.readTemp)
                    .font(.title.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(model.boosting ? Color.orange : Color.primary)
                Text(model.readDetail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("По умолчанию")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ColumnButton(title: "Как в macOS", prominent: model.controlMode == .mac) {
                    model.selectDefault()
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Мощность")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach([25, 50, 75, 100], id: \.self) { pct in
                        PowerStep(percent: pct, selected: model.controlMode == .power && model.powerLevel == pct) {
                            model.setPower(pct)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                ColumnButton(title: "Автобуст", prominent: model.controlMode == .auto) {
                    model.selectAutoBoost()
                }
                if model.controlMode == .auto {
                    SettingRow(label: "Старт °C", text: $model.triggerText, onEdit: { model.scheduleSettingsPush() }, onSubmit: { model.commitSettings() })
                    SettingRow(label: "Стоп °C", text: $model.releaseText, onEdit: { model.scheduleSettingsPush() }, onSubmit: { model.commitSettings() })
                }
            }

            Toggle("При входе", isOn: Binding(
                get: { model.loginItemOn },
                set: { _ in model.toggleLoginItem() }
            ))
            .toggleStyle(.checkbox)

            if !model.lastError.isEmpty {
                Text(model.lastError)
                    .foregroundStyle(.red)
                    .font(.caption)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ColumnButton(title: "Выход") {
                NotificationCenter.default.post(name: .macFanUserQuit, object: nil)
            }
        }
        .padding(16)
        .frame(width: 288)
        .task { model.refresh() }
    }
}

extension Notification.Name {
    static let macFanUserQuit = Notification.Name("macFanUserQuit")
}

/// Выход is the only quit that should stick. Control Center also asks the
/// process to terminate when it hides the sole menu-bar item.
@MainActor
final class MacFanDelegate: NSObject, NSApplicationDelegate {
    static var allowQuit = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(self, selector: #selector(userQuit), name: .macFanUserQuit, object: nil)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Self.allowQuit { return .terminateNow }
        showMenuBarItem()
        return .terminateCancel
    }

    @objc private func userQuit() {
        Self.allowQuit = true
        NSApp.terminate(nil)
    }
}

private func menuBarTemperatureImage(_ temp: String, frame: Int) -> NSImage {
    let font = NSFont.menuBarFont(ofSize: 0)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor.black
    ]
    let text = temp as NSString
    let textSize = text.size(withAttributes: attrs)
    // A 5pt speck rasterizes into a caret. Match the digit height so three
    // blades survive the menu-bar scale, still to the right of the number.
    let fan = max(11, textSize.height)
    let gap: CGFloat = 1
    let width = ceil(textSize.width + gap + fan)
    let height = ceil(max(textSize.height, fan))
    let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
        let baseline = (height - textSize.height) / 2
        text.draw(at: NSPoint(x: 0, y: baseline), withAttributes: attrs)
        let fanRect = NSRect(
            x: textSize.width + gap,
            y: baseline + (textSize.height - fan) / 2,
            width: fan,
            height: fan
        )
        drawMiniFan(in: fanRect, frame: frame)
        return true
    }
    image.isTemplate = true
    return image
}

private func drawMiniFan(in rect: NSRect, frame: Int) {
    guard let ctx = NSGraphicsContext.current?.cgContext else { return }
    ctx.saveGState()
    ctx.translateBy(x: rect.midX, y: rect.midY)
    // 12 frames per turn. Three blades, so a quarter-turn does not look identical.
    ctx.rotate(by: CGFloat(frame) * .pi / 6)
    ctx.setFillColor(NSColor.black.cgColor)
    let radius = min(rect.width, rect.height) * 0.48
    let sweep = CGFloat.pi * 0.46
    for index in 0..<3 {
        let mid = CGFloat(index) * (.pi * 2 / 3) - .pi / 2
        ctx.beginPath()
        ctx.move(to: .zero)
        ctx.addArc(
            center: .zero,
            radius: radius,
            startAngle: mid - sweep / 2,
            endAngle: mid + sweep / 2,
            clockwise: false
        )
        ctx.closePath()
        ctx.fillPath()
    }
    let hub = radius * 0.36
    ctx.fillEllipse(in: CGRect(x: -hub, y: -hub, width: hub * 2, height: hub * 2))
    ctx.restoreGState()
}

private struct MenuBarMark: View {
    let temp: String
    let spinning: Bool
    @State private var frame = 0

    var body: some View {
        // One bitmap: digits, then the fan. A separate symbol is promoted
        // to a full-height status icon on the left of the number.
        Image(nsImage: menuBarTemperatureImage(temp, frame: spinning ? frame : 0))
            .renderingMode(.template)
            .fixedSize()
            .accessibilityLabel(temp == "--" ? "MacFan" : "\(temp) градусов")
            .task(id: spinning) {
                frame = 0
                guard spinning else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(140))
                    if Task.isCancelled { return }
                    frame = (frame + 1) % 12
                }
            }
    }
}

@main
struct MacFanBarApp: App {
    @NSApplicationDelegateAdaptor(MacFanDelegate.self) var delegate
    @StateObject private var model: FanModel

    init() {
        // Control Center has a poisoned menu-bar record for the old bundle id.
        // The new id must inherit the same settings before FanModel reads them,
        // or a fresh domain would push the 70/60 defaults at the daemon.
        migrateMenuDefaults()
        unblockForeignMenuBarHide()
        showMenuBarItem()
        _model = StateObject(wrappedValue: FanModel())
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView(model: model)
        } label: {
            MenuBarMark(temp: model.menuTitle, spinning: model.boosting)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The previous bundle id is stuck inside another app's hidden menu-bar
/// record, so this build uses a new id. Copy the old settings across once.
private func migrateMenuDefaults() {
    let prefs = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Preferences")
    let old = prefs.appendingPathComponent("local.macfan.bar.plist")
    let new = prefs.appendingPathComponent("local.macfan.menu.plist")
    guard !FileManager.default.fileExists(atPath: new.path),
          FileManager.default.fileExists(atPath: old.path) else { return }
    do {
        try FileManager.default.copyItem(at: old, to: new)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: new.path)
    } catch {
        return
    }
}

/// Item-0 stored as hidden removes the only UI.
private func showMenuBarItem() {
    let defaults = UserDefaults.standard
    defaults.set(true, forKey: "NSStatusItem Visible Item-0")
    defaults.set(true, forKey: "NSStatusItem VisibleCC Item-0")
}

/// `group.com.apple.controlcenter` `trackedApplications` sometimes stores
/// this bundle inside another app's disallowed `menuItemLocations`. That
/// foreign record wins, and the status item is created already hidden.
private func unblockForeignMenuBarHide() {
    let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist")
    let bundleID = Bundle.main.bundleIdentifier ?? "local.macfan.menu"
    guard let data = try? Data(contentsOf: url) else { return }
    var format = PropertyListSerialization.PropertyListFormat.binary
    guard var root = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format) as? [String: Any],
          let tracked = root["trackedApplications"] as? Data else { return }
    var innerFormat = PropertyListSerialization.PropertyListFormat.binary
    guard var items = try? PropertyListSerialization.propertyList(from: tracked, options: [], format: &innerFormat) as? [Any] else { return }

    var changed = false
    for index in items.indices where index % 2 == 1 {
        guard var record = items[index] as? [String: Any] else { continue }
        if trackedBundleID(record["location"] as Any) == bundleID { continue }
        guard (record["isAllowed"] as? Bool) == false,
              let locations = record["menuItemLocations"] as? [Any] else { continue }
        let kept = locations.filter { trackedBundleID($0) != bundleID }
        if kept.count != locations.count {
            record["menuItemLocations"] = kept
            items[index] = record
            changed = true
        }
    }
    guard changed,
          let trackedOut = try? PropertyListSerialization.data(fromPropertyList: items, format: innerFormat, options: 0) else { return }
    root["trackedApplications"] = trackedOut
    guard let out = try? PropertyListSerialization.data(fromPropertyList: root, format: format, options: 0) else { return }
    do {
        try out.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    } catch {
        return
    }
}

private func trackedBundleID(_ value: Any) -> String? {
    guard let dict = value as? [String: Any] else { return nil }
    if let direct = dict["_0"] as? String { return direct }
    if let bundle = dict["bundle"] { return trackedBundleID(bundle) }
    return nil
}
