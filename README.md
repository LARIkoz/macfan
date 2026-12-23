# MacFan

Free macOS fan controller in Swift. Starts the fans BEFORE throttling:
when the hottest CPU core hits the trigger, MacFan forces max RPM
until the temperature falls to the release point. The minute setting
does not cut a hot auto-boost. It is only the cap used when the CPU
sensor stops answering.

Defaults: trigger 70C, release 60C, 2-minute sensor-loss cap, max RPM.

## Build

```sh
swift build -c release
```

Binaries: `.build/release/macfan` (CLI + daemon), `.build/release/MacFanBar`
(menu-bar app). No dependencies beyond system frameworks. Do not launch
the raw `MacFanBar` binary. See Open.

## Open

The app to launch is `MacFanBar.app` in this directory. It has no Dock
icon and no standalone window. The menu-bar mark is the whole-degree
temperature plus a three-blade fan the height of the digits, on their
right. The mark never moves; the panel shows when MacFan is forcing the
fans. The name
MacFan appears only inside the panel.

```sh
sh pack-app.sh && open MacFanBar.app
```

`pack-app.sh` is required. It sets the bundle id to `local.macfan.menu`
and ad-hoc signs the bundle so `Info.plist` is bound to the binary.
Running `.build/release/MacFanBar` directly leaves a linker signature
with an unbound plist. Control Center then hides the status item and
the app looks like it never opened.

Do not switch the bundle id back to `local.macfan.bar`. On this Mac that
id is stored inside another app's disallowed menu-bar record
(`com.stablyai.orca`, in
`~/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist`).
Control Center hides MacFan because of that foreign record even when
MacFan's own entry is allowed. At launch the app removes its current
bundle id from every other app's disallowed `menuItemLocations`. The
first launch also copies `~/Library/Preferences/local.macfan.bar.plist`
to `local.macfan.menu.plist` when the new file is missing, so the live
trigger and release stay as the user left them.

Login is already installed:
`~/Library/LaunchAgents/local.macfan.bar.plist` runs
`/usr/bin/open -a` this app at login (`RunAtLoad`). The agent label
stays `local.macfan.bar`; only the app bundle id changed. `open`
returns at once, so `launchctl` shows the agent as exited. That is
expected. The app process keeps running.

A fullscreen app hides the system menu bar. Move the pointer to the top
edge of the screen. The temperature mark is with the other status items
(on this Mac, just left of Stats).

Quit only with Выход in the panel. Do not bind
`MenuBarExtra(isInserted:)`: a stored "hidden" value removes the only
UI and leaves a live process with nothing on screen. Do not replace the
extra with a raw AppKit `NSStatusItem`. On macOS 26 that item lands on
a phantom row (about y=-1). The visible status row, including Stats, is
about y=-59. Check menu bar 2 of process MacFanBar, not Control
Center's menu bar.

The panel is one mode at a time. "Как в macOS" is stock macOS fan
control and clears the others. 25 / 50 / 75 / 100 hold that fraction of
each fan's range. "Автобуст" watches the trigger temperature and then
forces max RPM until the release temperature. Pressing the active mode
again returns to Mac. Trigger and release fields show only while
auto-boost is the mode.

## Use (no root needed for monitoring)

```sh
.build/release/macfan doctor    # environment report + verdicts
.build/release/macfan status    # fan RPMs and mode
.build/release/macfan temps     # per-core CPU temps + hottest
.build/release/macfan dump      # key probe (FNum, Ftst, mode spelling)
```

## Control (root needed for writes)

```sh
sudo .build/release/macfan boost --rpm 4000 --seconds 10  # force, then auto
sudo .build/release/macfan max --seconds 30               # max RPM, then auto
sudo .build/release/macfan auto                           # restore macOS control
sudo .build/release/macfan daemon --trigger 70 --release 60 --minutes 2 --rpm max
```

The `daemon` line is the first-install fallback. Once the menu has
written `/tmp/macfan-auto.json`, that file wins on the next poll. Do
not reinstall the daemon to change temperatures, and do not overwrite
the stored trigger and release.

Without root the daemon runs monitor-only: it logs startBoost/stopBoost
decisions without touching the fans.

The installed writer is `/usr/local/bin/macfan`, kept by LaunchDaemon
`system/local.macfan.daemon`. Menu clicks call it with `sudo -n`.
There is no administrator password dialog on a click. Turning a mode
off does not remove the daemon. If it is not running, the menu starts
it the same way.

The panel keeps one mode:

- "Как в macOS" restores the stock fan curve at once. This is the menu
  action that releases a power hold.
- 25 / 50 / 75 / 100 hold that fraction of each fan's own min–max.
  The hold has no timer.
- "Автобуст" arms the temperature rule. Fans stay at max RPM while the
  hottest CPU core remains above the release temperature, after the
  trigger has been reached. "Старт °C" and "Стоп °C" appear only in
  this mode. The menu writes `/tmp/macfan-auto.json`; the daemon
  rereads it every poll. If release is not below the trigger, the file
  is left unchanged.

Pressing the lit power step or the lit "Автобуст" button returns to
"Как в macOS" and clears the hold. A power step and Автобуст are not
on together. `/tmp/macfan-policy` is `off` during a power hold and
while Mac is in control. A missing file, or `on`, means the
temperature rule is armed.

`boost` and `max` with a positive duration are timed CLI boosts. They
are not a menu button. When the daemon is already running, `boost`,
`max`, and `auto` go through it and do not fight its hold. `auto` is
the same restore as "Как в macOS".

## Tests

```sh
swift test            # 31 tests incl. live SMC reads (safe, no writes)
sudo MACFAN_ALLOW_WRITE=1 swift test --filter LiveSMCTests.testFanWriteRoundtrip
```

## Notes

- Verified on MacBookPro18,2 (M1 Max): 2 fans, FNum=2, Ftst absent,
  uppercase F0Md/F1Md mode keys, `flt` RPM/temp encoding.
- Mode value 3 reads as auto (system-managed); 1 means forced.
- GPU Tg0x keys read low/flat when the GPU is power-gated idle and
  plausible values under load; boost logic uses CPU sensors only.
- Release always parks target at min before returning mode to auto, so a
  failed write cannot pin a fan high.
