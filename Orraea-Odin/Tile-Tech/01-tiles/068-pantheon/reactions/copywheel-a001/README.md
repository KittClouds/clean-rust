# PANTHEON-COPYWHEEL-a001 — Violet Lacey · Generalized Mathematical Acquisition Crucible

- **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Source:** [attempts/copywheel-a001/](../../attempts/copywheel-a001/)
- **Receipts & Artifacts:** [runs/copywheel-a001/](file:///C:/orraea-odin-target/pantheon/runs/copywheel-a001/)
- **Donors:** `16/16` verified (`118/118` files, `0` changed) · **Cold-H `CBWA_ABI_V2_5`:** `verified=true`
- **Native Hygiene:** `float_hits=0`, `do_hits=0`, `det_replay=true`, `3/3` Odin tests (`0` leaks), `131,076` real episodes (`78 ms`)
- **Highlights:**
  - `S1` (`GF(65537)` Sidon `N=16`): exact Py↔Odin parity (`128/128` for `k=0..8`, `0` false accepts, `128/128` adaptive `[4,8,16,24,32]`).
  - `S2` (`n=4..1024`): `CW-04` group-shift hits `129` queries (`16/16` support isolation) at `n=1024, k=4` vs `CW-01` dense `524,801` (**`4,068×`** fewer queries).
  - `S3`: `9/9` adversarial crucibles `64/64`, `0` false accepts.
  - `S4`: `CW-09`/`CW-10` optimizer theft `64/64` OOD transfer (`0` error) vs `0/64` passive/static baselines.
  - `ARTIFACT-MANIFEST.json`: `15` artifacts · SHA-256 `aa6577578c7aced7b3fa3313462ede4cb3c4287ffed0405075adb3947263838d`.
