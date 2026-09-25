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
