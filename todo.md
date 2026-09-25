# todo

- [x] Recon: hardware, SMC references, Reddit recommendations
- [x] SMC probe: dump keys on M1 Max (FNum=2, Ftst absent, F0Md uppercase)
- [x] MVP: MacFanSMC lib + macfan CLI + daemon + failsafe auto
- [x] Unit tests (21 pass) + live-read tests
- [x] Daemon decision tests (idle / startBoost / bad config)
- [x] Menubar app MacFanBar + pack-app.sh
- [x] Menubar v2: temp in bar, launch at login, manual boost, minimal menu
- [x] Daemon via LaunchDaemon (nohup-from-osascript died instantly, found live)
- [ ] Live fan-write test under sudo (needs password)
- [ ] Daemon end-to-end under sudo with low thresholds
- [ ] MacFanBar launch test
- [ ] Commit
