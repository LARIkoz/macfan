# MacFan SPEC

## Goal
Free macOS fan controller (Swift) that starts the fans BEFORE throttling:
when the hottest CPU core reaches XX, force maximum (or configured) RPM
for up to N minutes or until the temperature falls to YY.

Defaults: trigger 80C, release 60C, 2 minutes, max RPM.

## Non-goals
- No fan curves UI, no per-app profiles, no Windows/Linux.
- No kernel extension, no disabled SIP, no private daemon API beyond AppleSMC.

## Architecture
- `MacFanSMC` (Swift lib): AppleSMC user-client bridge, per-SoC temp catalog,
  fan probe, privileged write path, pure boost state machine.
- `macfan` (CLI): status, temps, dump, doctor (unprivileged); boost, max,
  auto, daemon (root for writes, monitor-only otherwise).
- `MacFanBar` (SwiftUI MenuBarExtra): in-process reads, privileged writes via
  osascript + sibling macfan binary.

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
- boosting + elapsed >= N minutes -> stopBoost, restore auto.
- boosting otherwise -> keepBoost (re-assert every 5th poll: thermalmonitord
  can otherwise reclaim control).
- Sensor gap (nil temp): never start blind, never stop on a transient gap.
- Release sequence per fan: target=min, mode=0, then Ftst=0 if present.
- SIGINT/SIGTERM run the same release sequence before exit.

## Safety
- RPM always clamped to each fan's [min, max]; never below min.
- Config rejected unless release < trigger and minutes > 0.
- Monitor-only mode without root: decisions logged, nothing written.
- Write test is short (~4s), slightly above min RPM, root + opt-in env only.

## Reddit grounding (2026-09-25, 50 threads / 2495 comments)
- r/macbookpro consensus: Apple curves are too conservative ("kicks in only
  after 100C for a long time"); free pick is Macs Fan Control, paid pick TG Pro.
- No dominant open-source pick found; Stats/iStat are monitor-only mentions.
- This project fills that gap: free, scriptable, auto-boost before 100C.
