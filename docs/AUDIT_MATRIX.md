# MacFanBar UI audit matrix (ui-criteria-audit, native-adapted)

This file is the 2026-09 audit snapshot. It is not the current open
procedure. How the app must be built and launched is README section
"Open", SPEC section "Menu bar app", and lessons.md 2026-10-05.
The live mark is whole-degree digits plus a tiny fan, bundle id
`local.macfan.menu`, with no Dock icon.

Method: screenshot both states (idle + boosting via `macfan manual`), visual
read of every element in both states, source-value checks for spacing/type
(SwiftUI styles are on-grid by construction). Pixel-diff probing was
attempted but is defeated by the native translucent popover (background
bleeds through); disclosed, not silently passed. Fix loop R1 -> R2.

## R1 findings

| #   | Finding                                                                                         | Layer              | Fix                                                      |
| --- | ----------------------------------------------------------------------------------------------- | ------------------ | -------------------------------------------------------- |
| F1  | Unit glyph inconsistent: menu `66.7C` vs bar `68°` vs labels `(°C)`                             | vision/craft       | `%.1f°C` in `statusLine`                                 |
| F2  | Two buttons named `Auto` / `Stop auto` do different things (immediate restore vs daemon toggle) | vision/familiarity | relabel `Fans auto` / `Stop auto-boost`                  |
| F3  | `Boost now` stays enabled while boosting                                                        | vision             | ACCEPT: re-asserts manual boost, harmless                |
| F4  | Bar icon at x=837 sits under the notch (invisible, unclickable by mouse)                        | C6/C9              | ESCALATE: no code fix; user Cmd-drags icons to make room |

## R2 matrix (all states re-shot)

| Block × state               | C1 spacing | C2 flat | C3 align       | C4 type          | C5 hairline | C6 visible | C7 tap         | C9 fit   | C10/C12 consistent |
| --------------------------- | ---------- | ------- | -------------- | ---------------- | ----------- | ---------- | -------------- | -------- | ------------------ |
| Header idle                 | ✓ 6        | ✓       | ✓ leading      | ✓ title3/callout | —           | ✓          | —              | ✓ 1 line | ✓                  |
| Header boosting             | ✓ 6        | ✓       | ✓ leading      | ✓ orange title3  | —           | ✓          | —              | ✓ 1 line | ✓                  |
| Buttons (3, centered group) | ✓ 6        | ✓       | ✓ center-group | ✓ native         | —           | ✓          | ✓ native bezel | ✓        | ✓                  |
| Login toggle                | ✓ 6        | ✓       | ✓ leading      | ✓ native         | —           | ✓          | ✓ native       | ✓        | ✓                  |
| Settings ×4                 | ✓ 8/12     | ✓       | ✓ leading      | ✓ caption/body   | —           | ✓          | ✓ native field | ✓        | ✓                  |
| Quit                        | ✓ 6        | ✓       | ✓ center-group | ✓                | —           | ✓          | ✓ native bezel | ✓        | ✓                  |
| Separators ×3               | —          | —       | —              | —                | ✓ single    | ✓          | —              | —        | ✓                  |

C7 note: macOS native bezels (~22pt), not the 44px iOS rule — platform-adapted pass.
C8 note: no custom glass; popover translucency is native — pass.

## Full sweep (same session)

- `swift test`: 37 tests, 2 skipped, 0 failures.
- CLI: status/temps/dump/doctor green; boost-no-root exit 2; bad config exit 64;
  bad rpm exit 64; `daemon --once` exit 0 one-shot line.
- LaunchDaemon: root pid live, 80/60/2/max, log ticking, self-releases manual
  boost (fans auto after expiry, verified).
- Login agent: RunAtLoad plist present; `open -a` job `not running` is expected.
- Sudoers: `/etc/sudoers.d/macfan` present, narrow NOPASSWD (no `print` — probe
  failure was correct secure behavior, verified via `ps` instead).
- Bar app: live, AX title `66°`, menu opens via AXPress in both states.
