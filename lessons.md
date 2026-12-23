# lessons

- 2026-09-25: SMC struct layout must include the UInt16 padding after keyInfo
  on Apple Silicon; without it the driver rejects calls, sometimes disguised
  as kIOReturnNotPrivileged.
- 2026-09-25: FNum is present on MacBookPro18,2 but missing on some Apple
  Silicon machines; fan discovery must probe F(n)Ac, not trust FNum.
- 2026-09-25: Mode-key casing is per-machine (F0Md here, F0md elsewhere);
  probe both spellings at runtime instead of hardcoding.
- 2026-09-25: Ftst is absent on this M1 Max, so direct mode writes are the
  only path; keep Ftst strictly as a fallback.
- 2026-09-25: Mode value 3 means system-managed auto on Apple Silicon; only
  1 means forced.
- 2026-09-25: RPM/temp codecs must dispatch on the SMC-declared type per key
  (flt vs sp78/fpe2 vary by SoC and key).
- 2026-09-25: Swift 6 rejects braces after switch case labels (unused closure
  error); write bare case bodies.
- 2026-09-25: reddit_research needs --topic-lens + --subreddit-mode only for
  hardware topics or discovery drifts into unrelated domains (OBD/SaaS).
- 2026-09-25: MenuBarExtra content (and its .task) exists only while the menu
  is open; menubar-title polling must live in the model init, not the view.
- 2026-09-25: MenuBarExtra popovers expose 0 AX windows; drive them by AX
  click on the menu-bar item and verify with screenshots, not AX queries.
- 2026-09-25: screencapture hides the cursor unless -C is passed; calibrate
  click coordinates with a visible marker first.
- 2026-09-25: GPU Tg0x keys are power-gated: flat low values at idle are
  firmware behavior, not a decode bug (53C observed under load).
- 2026-09-25: Keep menu-bar control logic in a library target (MacFanUI) so
  the exact button-handler code is unit-tested without GUI automation.
- 2026-09-25: Background jobs nohup'd from osascript-with-admin-privileges
  die with the AppleScript session before any output; host daemons in
  launchd (LaunchDaemon + KeepAlive) instead. Found live: user pressed
  Start auto, daemon pid was dead seconds later with an empty log.
- 2026-09-25: GUI/CLI contract must be tested, not eyeballed: menu sent
  `boost --rpm max` but CLI only accepted numbers (exit 64, silent fail).
  Fixed CLI to accept max + resolveRPM unit test; menu verified live.
- 2026-09-25: osascript-with-admin-privileges does NOT refresh the sudo
  timestamp (separate auth system); `sudo -n` after it still fails. For
  scripted root work use one osascript wrapping the whole script instead.
- 2026-09-25: Never cp-overwrite a RUNNING daemon binary: the kernel keeps
  the old code signature for the vnode and SIGKILLs new execs even when
  bytes are identical (proven: same sha256, Killed: 9). Always bootout
  first, then rm + fresh copy (fresh inode).
- 2026-09-25: Daemon request files need at-most-once (read+delete claim);
  a stale file otherwise triggers a phantom boost on every restart.
- 2026-09-25: To prove a release-temp trip live without waiting for
  cooling dynamics, install a tight trigger/release band straddling the
  current live temperature (e.g. 48/47.5 at 48C).
- 2026-09-25: MenuBarExtra without explicit `.menuBarExtraStyle(.window)`
  flattens controls into native menu rows: buttons lose bezels, grids
  stack, text fields vanish. Always pin .window for control popovers.
- 2026-09-25: Direct SMC writes fight the daemon's holds (it reasserts);
  route CLI boost/auto through the daemon channel whenever it runs.
- 2026-09-27: A macOS bordered button ignores .frame(maxWidth:) on itself
  and stays as wide as its title, so a stack of Boost / Fans auto /
  Stop looks centered and uneven next to full-width fields. Put
  .frame(maxWidth: .infinity) on the label text inside the button.
- 2026-09-27: Menu fields live in UserDefaults and do not change a daemon
  that was launched with different arguments. At 67C with the menu set
  to trigger 60 the fans stayed at 0 because the process was still
  `--trigger 70`. The daemon rereads `/tmp/macfan-auto.json` every poll.
- 2026-09-27: A 2-minute boost cap returns the fans to macOS while the
  CPU is still at 65–70C (two live stops at 65.6C and 70.3C, then 74–78C
  a minute later). Hold until release. Use the clock only when the
  sensor reading is missing. The old 80C trigger also waits until Apple
  has sometimes already started the fans; 70C starts while they are still
  at 0. Release 60C stays, because this machine's no-fan floor is ~55–65C.
- 2026-10-05: The menu-bar app "does not open" when Control Center hides
  its only status item. Two separate causes, both required:
  1. A linker-signed binary with Info.plist unbound (identifier
     `MacFanBar`, not the bundle id) is not mapped to a menu-bar app.
     `pack-app.sh` must `codesign --force --sign -` the bundle after
     writing Info.plist. Do not launch `.build/release/MacFanBar`.
  2. Bundle id `local.macfan.bar` is listed in `com.stablyai.orca`'s
     disallowed `menuItemLocations` in
     `~/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist`.
     Control Center logs `Moving host to blocked list` and
     `Requesting blocked host to not be visible`, then
     `NSStatusItemChangeVisibilityAction` visibility=0. MenuBarExtra
     then quits (`terminating on removal`) or, with `isInserted`, stays
     alive and draws nothing. The live bundle id is `local.macfan.menu`.
     Do not revert it. On launch, strip this bundle id from every other
     app's disallowed locations, and copy
     `~/Library/Preferences/local.macfan.bar.plist` to
     `local.macfan.menu.plist` once so the stored trigger and release
     are not replaced by the 70/60 code defaults. At the bundle-id
     switch those stored values were trigger 80 and release 50. A
     recheck later the same day read trigger 80, release 70,
     `/tmp/macfan-policy` off, and both fans forced at the 50% step
     (targets about 3423 and 3637). Do not write release back to 50
     and do not clear that hold.
     A raw AppKit NSStatusItem on macOS 26.5 lands at about y=-1 (phantom);
     visible status items, including Stats, sit at about y=-59. Keep
     SwiftUI MenuBarExtra, style `.window`, no `isInserted` binding.
     `applicationShouldTerminate` must cancel unless the user chose Выход.
     Login agent label stays `local.macfan.bar` and only `open -a`s the
     .app; `open` exiting 0 is normal. A fullscreen app (Orca here) covers
     the menu bar until the pointer touches the top edge. The mark is one
     template image: digits, then a three-blade fan the height of those
     digits. A 5pt fan rasterizes into a caret. It does not spin (since
     2026-12-23). A separate SF Symbol becomes a
     full-height icon on the left. Verify with the item's AX position on
     menu bar 2 of process MacFanBar (y near -59, non-zero width) and a
     screenshot of the revealed bar, not with Control Center's own menu
     bar (third-party items there are size 0).
- 2026-10-06: Base M1 (MacBookPro17,1, MacBookAir10,1, Macmini9,1) uses different
  SMC temperature keys than M1 Pro/Max (MacBookPro18,x): Te0a/Te3a (E-cores),
  Tp2a..Tp9a (P-cores), Tc0a..Tcaa (Core dies) instead of Tp09/Tp0T/Tp01..Tp0b.
  Probing both sets keeps universal M1 coverage without model guesswork.
- 2026-12-23: The spinning mark (12 frames, 140ms while fans are forced) cost
  about 20% of a core around the clock on a busy Mac; the static one costs 2%.
  Do not animate a MenuBarExtra label.
