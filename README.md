# MacFan

Free macOS fan controller in Swift. Starts the fans BEFORE throttling:
when the hottest CPU core hits the trigger, MacFan forces boost RPM for
up to N minutes or until the temperature falls to the release point.

Defaults: trigger 80C, release 60C, 2 minutes, max RPM.

## Build

```sh
swift build -c release
```

Binaries: `.build/release/macfan` (CLI + daemon), `.build/release/MacFanBar`
(menu-bar app). No dependencies beyond system frameworks.

Menu-bar .app bundle (no dock icon, hottest temp shown in the bar):

```sh
sh pack-app.sh && open MacFanBar.app
```

The menu is minimal: status line, Boost now / Auto / Start auto buttons,
a Launch at login toggle (LaunchAgent, no signing needed), four settings
(trigger / release / minutes / RPM), Quit.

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
sudo .build/release/macfan daemon --trigger 80 --release 60 --minutes 2 --rpm max
```

Without root the daemon runs monitor-only: it logs startBoost/stopBoost
decisions without touching the fans.

Start auto in the menu installs a LaunchDaemon (`local.macfan.daemon`,
KeepAlive, survives reboots) with the current settings baked in; Stop auto
removes it and restores macOS fan control. One password at install, then
Boost now / Auto go through the daemon with no further prompts
(`macfan manual --rpm max --seconds 120` does the same from the terminal).
`macfan boost`/`max`/`auto` also prefer the daemon channel when it runs
(promptless, no fighting the daemon's own holds) and fall back to direct
writes otherwise (root, prompts every time from the menu).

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
