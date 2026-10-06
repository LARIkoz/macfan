# MacFan SPEC

## Goal

Free macOS fan controller (Swift) that starts the fans BEFORE throttling:
when the hottest CPU core reaches XX, force maximum (or configured) RPM
until the temperature falls to YY. A missing sensor ends the boost after
N minutes so a dead read cannot pin the fans.

Defaults: trigger 70C, release 60C, 2-minute sensor-loss cap, max RPM.

## Non-goals

- No fan curves UI, no per-app profiles, no Windows/Linux.
- No kernel extension, no disabled SIP, no private daemon API beyond AppleSMC.

## Architecture

- `MacFanSMC` (Swift lib): AppleSMC user-client bridge, per-SoC temp catalog,
  fan probe, privileged write path, pure boost state machine.
- `macfan` (CLI): status, temps, dump, doctor (unprivileged); boost, max,
  auto, daemon (root for writes, monitor-only otherwise).
- `MacFanBar` (SwiftUI MenuBarExtra): in-process reads. Fan writes go
  through the running root daemon (`sudo -n /usr/local/bin/macfan`), not
  an administrator password dialog.

## Menu bar app

Open with `sh pack-app.sh && open MacFanBar.app`. Bundle id is
`local.macfan.menu`. `pack-app.sh` ad-hoc signs the bundle so Info.plist
is bound. There is no Dock icon (`LSUIElement`). The status item is a
`MenuBarExtra` with `.menuBarExtraStyle(.window)`. Its label is one
template image: whole-degree digits and a tiny fan in the degree slot.

Control Center hides a status item when its bundle id appears in another
app's disallowed `menuItemLocations` inside
`~/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist`.
`local.macfan.bar` is in that state on this Mac (foreign record
`com.stablyai.orca`). Before creating the extra, the app strips its own
bundle id out of every other disallowed record. The settings domain is
`local.macfan.menu`. The first launch copies `local.macfan.bar.plist`
when the new file is absent, so a fresh domain cannot push the code
defaults (70/60) over the user's trigger and release.

`applicationShouldTerminate` cancels every quit except Выход. A raw
AppKit `NSStatusItem` does not land on the visible menu bar on macOS 26.
`MenuBarExtra(isInserted:)` must not be used: a stored hidden value
removes the item and leaves the process up with no icon.

Login agent label `local.macfan.bar`
(`~/Library/LaunchAgents/local.macfan.bar.plist`) only runs
`open -a` the app at login. `open` exits immediately; the app process
is what stays up. A fullscreen app hides this menu bar until the
pointer touches the top edge of the screen.

The panel is one mode. "Как в macOS" restores the stock curve and is
the menu action that releases a hold. 25/50/75/100 hold that fraction
of each fan's range until another mode. "Автобуст" arms the temperature
rule; "Старт °C" and "Стоп °C" show only then, and the menu writes them
to `/tmp/macfan-auto.json`. Clicks use `sudo -n /usr/local/bin/macfan`.
The daemon stays installed across mode changes. Quit is Выход only.
Code defaults are trigger 70C and release 60C. A stored pair in
`local.macfan.menu` is the user's current choice and is not rewritten
to those defaults on launch.

## Hardware contract (verified on MacBookPro18,2 M1 Max, macOS 26.5.2)

- 2123 SMC keys; FNum=2 present; Ftst absent (direct mode writes only).
- Mode key is uppercase F0Md/F1Md here; other machines may use lowercase,
  so both spellings are probed at runtime, lowercase first.
- Fan RPM keys are `flt` (LE float32); CPU temps are `flt`; some generations
  use sp78/fpe2, so codecs dispatch on the SMC-declared type.
- Reads need no privilege. Writes need root. SMC result 0x84 = key absent,
  0x86 = read-only key.

## Boost policy

- Input: hottest of the probed CPU sensors each poll (1s default).
- idle + temp >= trigger -> startBoost (force mode, target RPM).
- boosting + temp <= release -> stopBoost, restore auto.
- boosting + temp still above release -> keepBoost, clock ignored.
- boosting + no temp for the whole sensor-loss cap -> stopBoost, restore auto.
- keepBoost re-asserts every 5th poll: thermalmonitord can otherwise
  reclaim control.
- Sensor gap (nil temp): never start blind, never stop on a transient gap.
- Release sequence per fan: target=min, mode=0, then Ftst=0 if present.
- SIGINT/SIGTERM run the same release sequence before exit.

## Safety

- RPM always clamped to each fan's [min, max]; never below min.
- Config rejected unless release < trigger and the sensor-loss cap > 0.
- Monitor-only mode without root: decisions logged, nothing written.
- Write test is short (~4s), slightly above min RPM, root + opt-in env only.

## Reddit grounding (2026-09-25, 50 threads / 2495 comments)

- r/macbookpro consensus: Apple curves are too conservative ("kicks in only
  after 100C for a long time"); free pick is Macs Fan Control, paid pick TG Pro.
- No dominant open-source pick found; Stats/iStat are monitor-only mentions.
- This project fills that gap: free, scriptable, auto-boost before 100C.
