# `MALLABOR-a002` — Baseline Fairness & Wall Audit

- **Wall (`ML2-G1`):** `wall_invariance_ok = true` (mutating hidden `habitat_id` and unused hidden `rng` produced byte-identical `etho_digest`, `ticks`, and `cost`). Zero bright-Eye imports (`bright_eye_hits = 0`), zero floats (`float_hits = 0`).
- **Comparator Separation:**
  - `TwoClock_Auditor` (`ML2-G3`) explicitly knows `WPW` and is labeled a **scripted comparator**.
  - `init:s_start` `40`-ep demo (`ML2-G4`) is explicitly quarantined as **`PRIVILEGED_DIAGNOSTIC_ONLY`**.
  - `Guarded_Split_Merge` (`ML2-G4`) uses raw candidate tracking strictly as an **external comparator** probing both `A` and `B` prior to merging `{0,6}` — never given to `Natural_Seeker`.
  - `Natural_Seeker` receives zero `WPW` spoilers, zero `init:s_start` keys, zero truth maps, zero coordinates, and zero geometry IDs.
- **Unmodified Twins Preserved:** `a001` `Garden 208008` reproduces verbatim (`D_KnowledgeOnly 45t` + `5` `CENSORED`), `X3` keeps pure alias baseline beside `local_step_hist`, `X4` keeps matched sham beside hub cut, `X5` keeps untagged baseline beside tagged+thief.
- **Attribution Transparency:** See [SOURCE-ATTRIBUTION.md](SOURCE-ATTRIBUTION.md) for exact SHA-256 and line-span traces of every inherited mechanism vs. bounded reimplementation.
